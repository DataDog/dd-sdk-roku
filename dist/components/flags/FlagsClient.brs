' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/flags/flagsProvider.bs"
' *****************************************************************
' * FlagsClient: the client layer of the flags client, with an
' *     OpenFeature-like API. It knows the provider only through the
' *     functions listed in flagsProvider.bs, so that it can move to a
' *     separate OpenFeature SDK later.
' *
' *     Getters run on the thread that owns this node (the render
' *     thread) and read a local copy of the assignments: they never
' *     wait for another thread.
' *****************************************************************

' ----------------------------------------------------------------
' Initialize the component
' ----------------------------------------------------------------
sub init()
    m.provider = invalid
end sub

' ----------------------------------------------------------------
' Connects the client to its provider. Called once by initializeFlags.
' @param agent (object) the FlagsAgent node
' ----------------------------------------------------------------
sub setup(agent as object)
    if (m.provider <> invalid)
        return
    end if
    m.top.agent = agent
    m.provider = flagsProviderCreate(agent.configuration, agent)
    agent.observeFieldScoped("snapshot", "onSnapshot")
    agent.observeFieldScoped("status", "onStatus")
    agent.observeFieldScoped("contextResult", "onContextResult")
    flagsProviderOnSnapshot(m.provider, agent.snapshot)
    status = agent.status
    if (status <> invalid and status.state <> invalid)
        m.top.state = status.state
    end if
    m.global.observeFieldScoped("datadogRumContext", "onRumContextChanged")
    rumContext = m.global.datadogRumContext
    if (rumContext <> invalid)
        flagsProviderOnRumView(m.provider, rumContext.viewId)
    end if
    if (m.provider.config.trackEvaluations)
        m.flushTimer = CreateObject("roSGNode", "Timer")
        m.flushTimer.repeat = true
        m.flushTimer.duration = m.provider.config.evaluationFlushIntervalMs / 1000
        m.flushTimer.observeFieldScoped("fire", "onFlushTimer")
        m.flushTimer.control = "start"
    end if
end sub

' ----------------------------------------------------------------
' Sets the evaluation context, and fetches its assignments.
' Previous assignments stay readable while the fetch is in progress.
' @param context (object) {targetingKey (string), attributes (assocarray of strings, numbers and booleans)}
' @return (integer) the request identifier, also found in the matching `contextResult` field update
' ----------------------------------------------------------------
function setEvaluationContext(context as object) as integer
    if (m.provider = invalid)
        ddLogError("The flags client is not set up; call datadogroku_initializeFlags first.")
        m.top.contextResult = {
            requestId: 0
            success: false
            error: "clientNotReady"
        }
        return 0
    end if
    return flagsProviderSetContext(m.provider, context)
end function

' ----------------------------------------------------------------
' @param key (string) the flag key
' @param defaultValue (boolean) the value returned on error
' @return (boolean) the flag value, or the default value on error
' ----------------------------------------------------------------
function getBooleanValue(key as string, defaultValue as boolean) as boolean
    return resolve(key, "boolean", defaultValue).value
end function

' ----------------------------------------------------------------
' @param key (string) the flag key
' @param defaultValue (string) the value returned on error
' @return (string) the flag value, or the default value on error
' ----------------------------------------------------------------
function getStringValue(key as string, defaultValue as string) as string
    return resolve(key, "string", defaultValue).value
end function

' ----------------------------------------------------------------
' @param key (string) the flag key
' @param defaultValue (dynamic) the value returned on error (integer or longinteger)
' @return (dynamic) the flag value (integer, or longinteger out of the 32-bit range), or the default value on error
' ----------------------------------------------------------------
function getIntegerValue(key as string, defaultValue as dynamic) as dynamic
    return resolve(key, "integer", defaultValue).value
end function

' ----------------------------------------------------------------
' @param key (string) the flag key
' @param defaultValue (dynamic) the value returned on error (float or double)
' @return (dynamic) the flag value as a double, or the default value on error
' ----------------------------------------------------------------
function getDoubleValue(key as string, defaultValue as dynamic) as dynamic
    return resolve(key, "float", defaultValue).value
end function

' ----------------------------------------------------------------
' @param key (string) the flag key
' @param defaultValue (dynamic) the value returned on error
' @return (dynamic) the flag value (assocarray or array), or the default value on error
' ----------------------------------------------------------------
function getObjectValue(key as string, defaultValue as dynamic) as dynamic
    return resolve(key, "object", defaultValue).value
end function

' ----------------------------------------------------------------
' @param key (string) the flag key
' @param defaultValue (boolean) the value returned on error
' @return (object) {flagKey, value, variant, reason, errorCode, errorMessage, flagMetadata}
' ----------------------------------------------------------------
function getBooleanDetails(key as string, defaultValue as boolean) as object
    return resolve(key, "boolean", defaultValue)
end function

' ----------------------------------------------------------------
' @param key (string) the flag key
' @param defaultValue (string) the value returned on error
' @return (object) {flagKey, value, variant, reason, errorCode, errorMessage, flagMetadata}
' ----------------------------------------------------------------
function getStringDetails(key as string, defaultValue as string) as object
    return resolve(key, "string", defaultValue)
end function

' ----------------------------------------------------------------
' @param key (string) the flag key
' @param defaultValue (dynamic) the value returned on error (integer or longinteger)
' @return (object) {flagKey, value, variant, reason, errorCode, errorMessage, flagMetadata}
' ----------------------------------------------------------------
function getIntegerDetails(key as string, defaultValue as dynamic) as object
    return resolve(key, "integer", defaultValue)
end function

' ----------------------------------------------------------------
' @param key (string) the flag key
' @param defaultValue (dynamic) the value returned on error (float or double)
' @return (object) {flagKey, value, variant, reason, errorCode, errorMessage, flagMetadata}
' ----------------------------------------------------------------
function getDoubleDetails(key as string, defaultValue as dynamic) as object
    return resolve(key, "float", defaultValue)
end function

' ----------------------------------------------------------------
' @param key (string) the flag key
' @param defaultValue (dynamic) the value returned on error
' @return (object) {flagKey, value, variant, reason, errorCode, errorMessage, flagMetadata}
' ----------------------------------------------------------------
function getObjectDetails(key as string, defaultValue as dynamic) as object
    return resolve(key, "object", defaultValue)
end function

' ----------------------------------------------------------------
' Sends the aggregated evaluations now.
' @param _ph (dynamic) no-op argument to avoid random crash on older Roku devices
' ----------------------------------------------------------------
sub flush(_ph = invalid as dynamic)
    if (m.provider <> invalid)
        flagsProviderFlush(m.provider)
    end if
end sub

' ----------------------------------------------------------------
' Private: resolves a flag through the provider
' @param key (string) the flag key
' @param requestedType (string) the requested value type
' @param defaultValue (dynamic) the value returned on error
' @return (object) the evaluation details
' ----------------------------------------------------------------
function resolve(key as string, requestedType as string, defaultValue as dynamic) as object
    if (m.provider = invalid)
        return {
            flagKey: key
            value: defaultValue
            variant: invalid
            reason: "ERROR"
            errorCode: "PROVIDER_NOT_READY"
            errorMessage: "The flags client is not set up."
            flagMetadata: {}
        }
    end if
    return flagsProviderResolve(m.provider, key, requestedType, defaultValue)
end function

' ----------------------------------------------------------------
' Private: observers of the provider
' ----------------------------------------------------------------
sub onSnapshot(event as object)
    flagsProviderOnSnapshot(m.provider, event.getData())
end sub

sub onStatus(event as object)
    status = event.getData()
    if (status = invalid)
        return
    end if
    if (status.state <> invalid and status.state <> m.top.state)
        m.top.state = status.state
    end if
    if (status.event <> invalid)
        m.top.providerEvent = {
            type: status.event
            state: status.state
            errorCode: status.errorCode
        }
    end if
end sub

sub onContextResult(event as object)
    m.top.contextResult = event.getData()
end sub

sub onRumContextChanged(event as object)
    rumContext = event.getData()
    if (rumContext <> invalid)
        flagsProviderOnRumView(m.provider, rumContext.viewId)
    end if
end sub

sub onFlushTimer()
    flagsProviderFlush(m.provider)
end sub