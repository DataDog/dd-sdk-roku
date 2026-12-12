' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/internalLogger.bs"
' *****************************************************************
' * FlagsFetcherTask: a background loop sending precompute assignments
' *     requests. It sends one request at a time and does not retry:
' *     a newer request cancels the one in flight.
' *****************************************************************

' ----------------------------------------------------------------
' Initialize the component
' ----------------------------------------------------------------
sub init()
    ddLogThread("FlagsFetcherTask.init()")
    m.port = createObject("roMessagePort")
    m.top.observeFieldScoped("request", m.port)
    m.top.functionName = "fetcherLoop"
    ' Callers set fields, then set control to "RUN"; never re-RUN this task (the port only reaches the first thread)
end sub

' ----------------------------------------------------------------
' Main fetcher loop
' ----------------------------------------------------------------
sub fetcherLoop()
    ddLogThread("FlagsFetcherTask.fetcherLoop()")
    m.requestTimeoutMs = m.top.requestTimeoutMs
    m.transfer = invalid
    m.pending = invalid
    while (true)
        timeoutMs = 0
        if (m.pending <> invalid)
            timeoutMs = m.pending.deadline - getUptimeMs()
            if (timeoutMs < 1)
                timeoutMs = 1
            end if
        end if
        msg = wait(timeoutMs, m.port)
        msgType = type(msg)
        if (msg = invalid)
            if (m.pending <> invalid and getUptimeMs() >= m.pending.deadline)
                ddLogWarning("The feature flags request timed out.")
                finishRequest(0, "", "", "timeout")
            end if
        else if (msgType = "roSGNodeEvent" and msg.getField() = "request")
            startRequest(msg.getData())
        else if (msgType = "roUrlEvent")
            onUrlEvent(msg)
        end if
    end while
end sub

' ----------------------------------------------------------------
' Sends a request, after cancelling the one in flight
' @param request (dynamic) {seq, url, headers, body}
' ----------------------------------------------------------------
sub startRequest(request as dynamic)
    if (request = invalid or request.url = invalid or request.url = "")
        return
    end if
    if (m.transfer <> invalid)
        ddLogVerbose("Cancelling the previous feature flags request")
        m.transfer.AsyncCancel()
        m.transfer = invalid
    end if
    transfer = CreateObject("roUrlTransfer")
    transfer.SetUrl(request.url)
    transfer.SetMessagePort(m.port)
    transfer.RetainBodyOnError(true)
    transfer.EnableEncodings(true)
    if (not transfer.SetCertificatesFile("common:/certs/ca-bundle.crt"))
        ddLogWarning("Error setting the common certificates file to the feature flags request.")
    end if
    transfer.SetHeaders((function(request)
            __bsConsequent = request.headers
            if __bsConsequent <> invalid then
                return __bsConsequent
            else
                return {}
            end if
        end function)(request))
    transfer.SetRequest("POST")
    m.pending = {
        seq: request.seq
        identity: transfer.GetIdentity()
        deadline: getUptimeMs() + m.requestTimeoutMs
    }
    if (transfer.AsyncPostFromString((function(request)
            __bsConsequent = request.body
            if __bsConsequent <> invalid then
                return __bsConsequent
            else
                return ""
            end if
        end function)(request)))
        m.transfer = transfer
    else
        ddLogWarning("Unable to start the feature flags request.")
        finishRequest(0, "", "", "network")
    end if
end sub

' ----------------------------------------------------------------
' Handles the completion of a request
' @param event (object) the roUrlEvent
' ----------------------------------------------------------------
sub onUrlEvent(event as object)
    if (m.pending = invalid or event.GetSourceIdentity() <> m.pending.identity)
        ' A response for a cancelled request
        return
    end if
    if (event.GetInt() <> 1)
        return
    end if
    status = event.GetResponseCode()
    selectionIgnored = ""
    headers = event.GetResponseHeaders()
    if (headers <> invalid)
        for each name in headers
            if (LCase(name) = "dd-flag-selection-ignored")
                selectionIgnored = headers[name]
            end if
        end for
    end if
    failure = ""
    if (status <= 0)
        ddLogWarning("The feature flags request failed: " + event.GetFailureReason())
        status = 0
        failure = "network"
    end if
    finishRequest(status, event.GetString(), selectionIgnored, failure)
end sub

' ----------------------------------------------------------------
' Publishes the result of the pending request
' @param status (integer) the HTTP status code, or 0 when the request failed
' @param body (string) the response body
' @param selectionIgnored (string) the value of the DD-Flag-Selection-Ignored header
' @param failure (string) "" on completion, else "network" or "timeout"
' ----------------------------------------------------------------
sub finishRequest(status as integer, body as string, selectionIgnored as string, failure as string)
    if (m.pending = invalid)
        return
    end if
    seq = m.pending.seq
    if (m.transfer <> invalid and failure = "timeout")
        m.transfer.AsyncCancel()
    end if
    m.transfer = invalid
    m.pending = invalid
    m.top.response = {
        seq: seq
        status: status
        body: body
        selectionIgnored: selectionIgnored
        failure: failure
    }
end sub

' ----------------------------------------------------------------
' @return (longinteger) a monotonic time in milliseconds
' ----------------------------------------------------------------
function getUptimeMs() as longinteger
    if (m.uptime = invalid)
        m.uptime = CreateObject("roTimespan")
    end if
    uptime& = m.uptime.TotalMilliseconds()
    return uptime&
end function