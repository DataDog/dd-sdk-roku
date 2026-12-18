' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/datadogSdk.bs"
'import "pkg:/source/internalLogger.bs"
'import "pkg:/source/timeUtils.bs"
'import "pkg:/source/flags/flagsConfiguration.bs"
'import "pkg:/source/flags/flagsPrecompute.bs"
'import "pkg:/source/flags/flagsEvaluation.bs"
'import "pkg:/source/flags/flagsEvaluationTelemetry.bs"
'import "pkg:/source/flags/flagsStore.bs"
' *****************************************************************
' * FlagsAgent: the provider layer of the flags client. A background
' *     loop that fetches assignments, caches them, tracks the client
' *     state, and writes exposure and evaluation events.
' *     The FlagsClient reads the published snapshot locally, so flag
' *     evaluations never wait for this loop.
' *****************************************************************

' ----------------------------------------------------------------
' Initialize the component
' ----------------------------------------------------------------
sub init()
    ddLogThread("FlagsAgent.init()")
    m.port = createObject("roMessagePort")
    m.top.observeFieldScoped("setContext", m.port)
    m.top.observeFieldScoped("trackExposure", m.port)
    m.top.observeFieldScoped("trackEvaluations", m.port)
    m.top.functionName = "flagsAgentLoop"
    ' Callers set fields, then set control to "RUN"; never re-RUN this task (the port only reaches the first thread)
end sub

' ----------------------------------------------------------------
' Main FlagsAgent loop
' ----------------------------------------------------------------
sub flagsAgentLoop()
    ddLogThread("FlagsAgent.flagsAgentLoop()")
    setup()
    while (true)
        msg = wait(nextTimeoutMs(), m.port)
        if (msg = invalid)
            onTimer()
        else if (type(msg) = "roSGNodeEvent")
            fieldName = msg.getField()
            if (fieldName = "setContext")
                onSetContext(msg.getData())
            else if (fieldName = "response")
                onResponse(msg.getData())
            else if (fieldName = "trackExposure")
                onTrackExposure(msg.getData())
            else if (fieldName = "trackEvaluations")
                onTrackEvaluations(msg.getData())
            end if
        end if
    end while
end sub

sub setup()
    ' 1. Cache injected dependencies and configuration
    fields = m.top.getFields()
    m.config = fields.configuration
    m.clientName = fields.clientName
    m.uploader = fields.uploader
    m.fetcher = fields.fetcher 'allow tests to inject a mock
    m.exposureWriter = fields.exposureWriter 'allow tests to inject a mock
    m.evaluationWriter = fields.evaluationWriter 'allow tests to inject a mock
    m.scope = flagsStoreScope(m.config.site, m.config.env, m.config.clientToken)
    m.uptime = CreateObject("roTimespan")
    m.seq = 0
    m.current = invalid
    m.snapshot = invalid
    m.state = "notReady"
    m.staleNotified = false
    m.expiredNotified = false
    m.hadRequest = false
    m.snapshotJson = ""
    ' 2. Start the fetcher
    if (m.fetcher = invalid) 'skipped in tests (mock pre-injected)
        m.fetcher = CreateObject("roSGNode", "FlagsFetcherTask")
        m.fetcher.control = "RUN"
        m.top.fetcher = m.fetcher
    end if
    m.fetcher.observeFieldScoped("response", m.port)
    ' 3. Configure writers and register the tracks on the shared uploader
    if (m.config.trackExposures)
        if (m.exposureWriter = invalid)
            m.exposureWriter = CreateObject("roSGNode", "WriterTask")
            m.top.exposureWriter = m.exposureWriter
        end if
        m.exposureWriter.setFields({
            trackType: "exposures"
            payloadSeparator: chr(10)
        })
        registerFlagsTrack("exposures", "exposures", m.config.customExposureEndpoint, "", "", "text/plain;charset=UTF-8")
    end if
    if (m.config.trackEvaluations)
        if (m.evaluationWriter = invalid)
            m.evaluationWriter = CreateObject("roSGNode", "WriterTask")
            m.top.evaluationWriter = m.evaluationWriter
        end if
        m.evaluationWriter.setFields({
            trackType: "flagevaluation"
            payloadSeparator: ","
        })
        prefix = flagsEvaluationBatchPrefix(m.config.service, m.config.env, m.config.version, m.config.applicationId)
        registerFlagsTrack("flagevaluation", "flagevaluation", m.config.customEvaluationEndpoint, prefix, "]}", "application/json")
    end if
    ' 4. Restore the cached snapshot
    restoreSnapshot()
    publishStatus(invalid, invalid)
end sub

' ----------------------------------------------------------------
' Registers an upload track on the shared uploader
' @param name (string) the track name
' @param track (TrackType) the track type, also used as the intake path
' @param customUrl (string) a custom intake URL, or ""
' @param payloadPrefix (string) the payload prefix
' @param payloadPostfix (string) the payload postfix
' @param contentType (string) the content type
' ----------------------------------------------------------------
sub registerFlagsTrack(name as string, track as object, customUrl as string, payloadPrefix as string, payloadPostfix as string, contentType as string)
    if (m.uploader = invalid)
        ddLogWarning("No uploader available, feature flags " + name + " won't be uploaded")
        return
    end if
    url = customUrl
    queryParams = {
        ddsource: agentSource()
    }
    if (url = "")
        url = getIntakeUrl(m.config.site, track)
    else if (url.Instr("?") >= 0)
        url = url + "&ddsource=" + agentSource()
        queryParams = invalid
    end if
    trackId = "flags_" + name + "_" + m.top.threadInfo().node.address
    m.uploader.setFields({
        registerTrack: {
            id: trackId
            info: {
                url: url
                trackType: track
                payloadPrefix: payloadPrefix
                payloadPostfix: payloadPostfix
                contentType: contentType
                queryParams: queryParams
            }
        }
    })
end sub

' ----------------------------------------------------------------
' Loads the cached snapshot, if any. It is served with reason CACHED until a fresh fetch.
' ----------------------------------------------------------------
sub restoreSnapshot()
    json = flagsStoreRead(m.clientName)
    if (json = "")
        return
    end if
    snapshot = flagsDeserializeSnapshot(json, m.scope, m.config.flagSelection)
    if (snapshot = invalid)
        return
    end if
    if (m.config.expireAfterMs <> invalid and flagsSnapshotAge(snapshot, getTimestamp()) >= m.config.expireAfterMs)
        ddLogInfo("Ignoring expired cached flags")
        return
    end if
    ddLogInfo("Restored cached feature flags")
    snapshot.cached = true
    m.snapshot = snapshot
    m.snapshotJson = json
    publishSnapshot()
end sub

' ----------------------------------------------------------------
' Handles a new evaluation context: sends a request for its assignments
' @param data (dynamic) {requestId, context}
' ----------------------------------------------------------------
sub onSetContext(data as dynamic)
    if (data = invalid)
        return
    end if
    requestId = (function(data)
            __bsConsequent = data.requestId
            if __bsConsequent <> invalid then
                return __bsConsequent
            else
                return 0
            end if
        end function)(data)
    context = flagsNormalizeContext(data.context)
    if (context = invalid)
        ddLogError("Invalid feature flags evaluation context: it needs a string targetingKey and an attributes associative array.")
        m.current = invalid
        m.snapshot = invalid
        m.snapshotJson = ""
        publishSnapshot("INVALID_CONTEXT")
        setState("error", "error", "INVALID_CONTEXT")
        publishContextResult(requestId, "invalidContext")
        return
    end if
    url = m.config.customFlagsEndpoint
    if (url = "")
        url = flagsAssignmentsUrl(m.config.site)
    end if
    m.seq = m.seq + 1
    isFirst = not m.hadRequest
    m.hadRequest = true
    m.current = {
        seq: m.seq
        requestId: requestId
        context: context
        requestDate: getTimestamp()
        resultSent: false
        deadline: invalid
    }
    if (isFirst and m.config.initializationTimeoutMs > 0)
        m.current.deadline = m.uptime.TotalMilliseconds() + m.config.initializationTimeoutMs
    end if
    setState("reconciling", "reconciling", invalid)
    if (url = "")
        onFailure("networkError", "PROVIDER_NOT_READY")
        return
    end if
    m.fetcher.request = {
        seq: m.seq
        url: url
        headers: flagsBuildRequestHeaders(m.config, context)
        body: flagsBuildRequestBody(m.config.env, context, m.config.flagSelection, sdkVersion())
    }
end sub

' ----------------------------------------------------------------
' Handles a fetcher response. A response for an older request is dropped.
' @param response (dynamic) {seq, status, body, selectionIgnored, failure}
' ----------------------------------------------------------------
sub onResponse(response as dynamic)
    if (response = invalid or m.current = invalid or response.seq <> m.current.seq)
        ddLogVerbose("Dropping a late feature flags response")
        return
    end if
    status = response.status
    if (status >= 200 and status < 300)
        parsed = flagsParseResponse((function(response)
                __bsConsequent = response.body
                if __bsConsequent <> invalid then
                    return __bsConsequent
                else
                    return ""
                end if
            end function)(response))
        if (parsed = invalid)
            ddLogError("Received an invalid feature flags response")
            onFailure("invalidResponse", "PROVIDER_NOT_READY")
            return
        end if
        if (m.config.flagSelection <> invalid and response.selectionIgnored <> invalid and response.selectionIgnored <> "")
            ddLogError("flagSelection was ignored by the server (" + response.selectionIgnored + "). Loaded the full flag configuration.")
        end if
        onSuccess(parsed)
    else if (flagsIsAuthorizationFailure(status, (function(response)
            __bsConsequent = response.body
            if __bsConsequent <> invalid then
                return __bsConsequent
            else
                return ""
            end if
        end function)(response)))
        ddLogError("The feature flags assignment token was rejected")
        onFailure("assignmentAuthorizationFailed", "GENERAL")
    else
        ddLogWarning("The feature flags request failed with status " + status.toStr())
        onFailure("networkError", "PROVIDER_NOT_READY")
    end if
end sub

' ----------------------------------------------------------------
' Installs fresh assignments
' @param parsed (object) {flags, observeFullEvaluationData}
' ----------------------------------------------------------------
sub onSuccess(parsed as object)
    request = m.current
    m.current = invalid
    previous = m.snapshot
    m.snapshot = {
        flags: parsed.flags
        context: {
            targetingKey: request.context.targetingKey
            attributes: request.context.attributes
        }
        requestDate: request.requestDate
        selection: m.config.flagSelection
        observeFullEvaluationData: parsed.observeFullEvaluationData
        cached: false
        errorCode: invalid
    }
    m.snapshotJson = flagsSerializeSnapshot(m.snapshot, m.scope)
    flagsStoreWrite(m.clientName, m.snapshotJson)
    m.staleNotified = false
    m.expiredNotified = false
    publishSnapshot()
    if (previous = invalid or not flagsContextsEqual(previous.context, m.snapshot.context))
        publishStatus("contextChanged", invalid)
    end if
    publishStatus("configurationChanged", invalid)
    if (isSnapshotStale())
        m.staleNotified = true
        setState("stale", "stale", invalid)
    else
        setState("ready", "ready", invalid)
    end if
    if (not request.resultSent)
        publishContextResult(request.requestId, invalid)
    end if
end sub

' ----------------------------------------------------------------
' Handles a failed request. Assignments of the same context stay readable (state stale).
' @param contextError (string) the error reported to setEvaluationContext (see FlagsContextError)
' @param errorCode (string) the evaluation error code when no assignments stay readable
' ----------------------------------------------------------------
sub onFailure(contextError as string, errorCode as string)
    request = m.current
    m.current = invalid
    if (request = invalid)
        return
    end if
    fallBackToStale(request, errorCode)
    if (not request.resultSent)
        publishContextResult(request.requestId, contextError)
    end if
end sub

' ----------------------------------------------------------------
' Moves to state stale when the assignments of the request's context are readable, else to state error
' @param request (object) the current request
' @param errorCode (string) the evaluation error code when no assignments stay readable
' ----------------------------------------------------------------
sub fallBackToStale(request as object, errorCode as string)
    if (m.snapshot <> invalid and m.snapshot.errorCode = invalid and flagsContextsEqual(m.snapshot.context, request.context))
        publishStatus("error", invalid)
        setState("stale", "stale", invalid)
    else
        m.snapshot = invalid
        m.snapshotJson = ""
        publishSnapshot(errorCode)
        setState("error", "error", errorCode)
    end if
end sub

' ----------------------------------------------------------------
' @return (integer) the delay until the next timer in milliseconds, or 0 to wait for messages only
' ----------------------------------------------------------------
function nextTimeoutMs() as integer
    delays = []
    if (m.current <> invalid and m.current.deadline <> invalid and not m.current.resultSent)
        delays.push(m.current.deadline - m.uptime.TotalMilliseconds())
    end if
    if (m.snapshot <> invalid)
        ageMs& = flagsSnapshotAge(m.snapshot, getTimestamp())
        if (m.config.staleAfterMs <> invalid and not m.staleNotified)
            delays.push(m.config.staleAfterMs - ageMs&)
        end if
        if (m.config.expireAfterMs <> invalid and not m.expiredNotified)
            delays.push(m.config.expireAfterMs - ageMs&)
        end if
    end if
    if (delays.count() = 0)
        return 0
    end if
    smallest& = delays[0]
    for each delay in delays
        if (delay < smallest&)
            smallest& = delay
        end if
    end for
    if (smallest& < 1)
        return 1
    end if
    if (smallest& > 2147483647&)
        return 2147483647
    end if
    timeout% = smallest&
    return timeout%
end function

' ----------------------------------------------------------------
' Handles the initialization timeout and the age limits of the assignments
' ----------------------------------------------------------------
sub onTimer()
    request = m.current
    if (request <> invalid and request.deadline <> invalid and not request.resultSent and m.uptime.TotalMilliseconds() >= request.deadline)
        ddLogWarning("Feature flags initialization timed out; the request continues.")
        request.resultSent = true
        publishContextResult(request.requestId, "initializationTimedOut")
        if (m.snapshot <> invalid and flagsContextsEqual(m.snapshot.context, request.context))
            setState("stale", "stale", invalid)
        else
            setState("error", "error", "PROVIDER_NOT_READY")
        end if
    end if
    if (m.snapshot = invalid)
        return
    end if
    if (m.config.expireAfterMs <> invalid and not m.expiredNotified and flagsSnapshotAge(m.snapshot, getTimestamp()) >= m.config.expireAfterMs)
        m.expiredNotified = true
        m.staleNotified = true
        if (m.state <> "reconciling")
            setState("error", "error", "GENERAL")
        end if
    else if (isSnapshotStale() and not m.staleNotified)
        m.staleNotified = true
        if (m.state = "ready")
            setState("stale", "stale", invalid)
        end if
    end if
end sub

' ----------------------------------------------------------------
' @return (boolean) true if the readable assignments reached staleAfter
' ----------------------------------------------------------------
function isSnapshotStale() as boolean
    if (m.snapshot = invalid or m.config.staleAfterMs = invalid)
        return false
    end if
    return flagsSnapshotAge(m.snapshot, getTimestamp()) >= m.config.staleAfterMs
end function

' ----------------------------------------------------------------
' Writes an exposure event
' @param event (dynamic) the exposure event
' ----------------------------------------------------------------
sub onTrackExposure(event as dynamic)
    if (event <> invalid and m.exposureWriter <> invalid)
        m.exposureWriter.writeEvent = FormatJson(event)
    end if
end sub

' ----------------------------------------------------------------
' Writes aggregated evaluation rows, a few kilobytes per write to limit rendezvous
' @param rows (dynamic) an array of evaluation rows
' ----------------------------------------------------------------
sub onTrackEvaluations(rows as dynamic)
    if (rows = invalid or m.evaluationWriter = invalid)
        return
    end if
    chunk = ""
    for each row in rows
        json = FormatJson(row)
        if (chunk <> "" and chunk.Len() + json.Len() > 8192)
            m.evaluationWriter.writeEvent = chunk
            chunk = ""
        end if
        if (chunk = "")
            chunk = json
        else
            chunk = chunk + "," + json
        end if
    end for
    if (chunk <> "")
        m.evaluationWriter.writeEvent = chunk
    end if
end sub

' ----------------------------------------------------------------
' Changes the state, and publishes it with the given event
' @param state (string) the new state (see FlagsState)
' @param eventType (dynamic) the event to publish (see FlagsEventType), or invalid
' @param errorCode (dynamic) the error code for state error, or invalid
' ----------------------------------------------------------------
sub setState(state as string, eventType as dynamic, errorCode as dynamic)
    m.state = state
    publishStatus(eventType, errorCode)
end sub

' ----------------------------------------------------------------
' @param eventType (dynamic) the event to publish (see FlagsEventType), or invalid
' @param errorCode (dynamic) the error code, or invalid
' ----------------------------------------------------------------
sub publishStatus(eventType as dynamic, errorCode as dynamic)
    m.top.status = {
        state: m.state
        event: eventType
        errorCode: errorCode
    }
end sub

' ----------------------------------------------------------------
' Publishes the readable snapshot to the FlagsClient
' @param errorCode (dynamic) the evaluation error code when no assignments are readable, or invalid
' ----------------------------------------------------------------
sub publishSnapshot(errorCode = invalid as dynamic)
    cached = false
    if (m.snapshot <> invalid)
        cached = m.snapshot.cached
    end if
    m.top.snapshot = {
        json: (function(m)
                __bsConsequent = m.snapshotJson
                if __bsConsequent <> invalid then
                    return __bsConsequent
                else
                    return ""
                end if
            end function)(m)
        cached: cached
        errorCode: errorCode
    }
end sub

' ----------------------------------------------------------------
' @param requestId (dynamic) the request identifier returned by setEvaluationContext
' @param contextError (dynamic) the error (see FlagsContextError), or invalid on success
' ----------------------------------------------------------------
sub publishContextResult(requestId as dynamic, contextError as dynamic)
    m.top.contextResult = {
        requestId: requestId
        success: (contextError = invalid)
        error: contextError
    }
end sub