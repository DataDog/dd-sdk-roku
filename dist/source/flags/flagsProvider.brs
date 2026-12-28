' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/internalLogger.bs"
'import "pkg:/source/timeUtils.bs"
'import "pkg:/source/flags/flagsConfiguration.bs"
'import "pkg:/source/flags/flagsEvaluation.bs"
'import "pkg:/source/flags/flagsExposures.bs"
'import "pkg:/source/flags/flagsEvaluationTelemetry.bs"
'import "pkg:/source/flags/flagsStore.bs"
'*****************************************************************
'* Feature Flags: the Datadog provider, as seen by the client layer.
'* The provider resolves flags against a local copy of the snapshot
'* published by the FlagsAgent, then records exposures, evaluations
'* and RUM feature flags. It runs on the thread that owns the
'* FlagsClient node, so a resolution never waits for another thread.
'*
'* The client layer only uses the functions of this file:
'*  - flagsProviderCreate
'*  - flagsProviderResolve
'*  - flagsProviderSetContext
'*  - flagsProviderOnSnapshot
'*  - flagsProviderFlush
'*****************************************************************

' ----------------------------------------------------------------
' @param configuration (object) the normalized flags configuration
' @param agent (dynamic) the FlagsAgent node, or invalid in tests
' @return (object) the provider state
' ----------------------------------------------------------------
function flagsProviderCreate(configuration as object, agent as dynamic) as object
    rumReported = {}
    rumReported.SetModeCaseSensitive()
    return {
        config: configuration
        agent: agent
        snapshot: invalid
        exposures: flagsLruCreate(flagsExposureCacheCapacity())
        aggregator: flagsAggregatorCreate()
        rumReported: rumReported
        rumViewId: invalid
        nextRequestId: 1
        pendingExposures: []
    }
end function

' ----------------------------------------------------------------
' Installs a snapshot published by the FlagsAgent
' @param provider (object) the provider state
' @param published (dynamic) {json, cached, errorCode}
' ----------------------------------------------------------------
sub flagsProviderOnSnapshot(provider as object, published as dynamic)
    if (published = invalid)
        return
    end if
    snapshot = invalid
    if (published.json <> invalid and published.json <> "")
        snapshot = flagsDeserializeSnapshot(published.json, invalid, provider.config.flagSelection)
    end if
    if (snapshot <> invalid)
        snapshot.cached = (published.cached = true)
    else if (published.errorCode <> invalid)
        snapshot = {
            flags: {}
            context: invalid
            requestDate: 0
            cached: false
            errorCode: published.errorCode
            observeFullEvaluationData: false
        }
    end if
    provider.snapshot = snapshot
end sub

' ----------------------------------------------------------------
' Sends a new evaluation context to the FlagsAgent
' @param provider (object) the provider state
' @param context (dynamic) the evaluation context given by the customer
' @return (integer) the request identifier, also found in the matching contextResult
' ----------------------------------------------------------------
function flagsProviderSetContext(provider as object, context as dynamic) as integer
    requestId = provider.nextRequestId
    provider.nextRequestId = requestId + 1
    if (provider.agent <> invalid)
        provider.agent.setContext = {
            requestId: requestId
            context: context
        }
    end if
    return requestId
end function

' ----------------------------------------------------------------
' Resolves a flag, and records the evaluation.
' @param provider (object) the provider state
' @param flagKey (string) the flag key
' @param requestedType (string) the requested value type (see FlagValueType)
' @param defaultValue (dynamic) the value to return on error
' @return (object) the details: {flagKey, value, variant, reason, errorCode, errorMessage, flagMetadata}
' ----------------------------------------------------------------
function flagsProviderResolve(provider as object, flagKey as string, requestedType as string, defaultValue as dynamic) as object
    nowMs& = getTimestamp()
    config = provider.config
    snapshot = provider.snapshot
    details = flagsEvaluate(snapshot, flagKey, requestedType, defaultValue, nowMs&, config.staleAfterMs, config.expireAfterMs)
    assignment = details.assignment
    details.Delete("assignment")
    context = invalid
    if (snapshot <> invalid)
        context = snapshot.context
    end if
    if (details.errorCode = invalid and context <> invalid)
        if (flagsShouldLogExposure(provider.exposures, context.targetingKey, flagKey, assignment) and config.trackExposures)
            flagsProviderSendExposure(provider, flagsBuildExposureEvent(flagKey, assignment, context, nowMs&))
        end if
        if (config.rumIntegrationEnabled)
            flagsProviderReportToRum(provider, flagKey, assignment.variationKey)
        end if
    end if
    if (config.trackEvaluations)
        observeFull = false
        if (snapshot <> invalid)
            observeFull = (snapshot.observeFullEvaluationData = true)
        end if
        count = flagsAggregatorRecord(provider.aggregator, flagKey, assignment, context, details.errorCode, observeFull, nowMs&)
        if (count >= flagsMaxAggregations())
            flagsProviderFlush(provider)
        end if
    end if
    return details
end function

' ----------------------------------------------------------------
' Sends the aggregated evaluations to the FlagsAgent
' @param provider (object) the provider state
' ----------------------------------------------------------------
sub flagsProviderFlush(provider as object)
    rows = flagsAggregatorDrain(provider.aggregator)
    if (rows.count() > 0 and provider.agent <> invalid)
        provider.agent.trackEvaluations = rows
    end if
end sub

' ----------------------------------------------------------------
' @param provider (object) the provider state
' @param event (object) the exposure event
' ----------------------------------------------------------------
sub flagsProviderSendExposure(provider as object, event as object)
    if (provider.agent <> invalid)
        provider.agent.trackExposure = event
    else
        provider.pendingExposures.push(event)
    end if
end sub

' ----------------------------------------------------------------
' Adds the flag to the active RUM view, once per flag and variant in each view
' @param provider (object) the provider state
' @param flagKey (string) the flag key
' @param variant (string) the variant served
' ----------------------------------------------------------------
sub flagsProviderReportToRum(provider as object, flagKey as string, variant as string)
    if (provider.rumReported[flagKey] = variant)
        return
    end if
    rumAgent = m.global.datadogRumAgent
    if (rumAgent = invalid)
        return
    end if
    provider.rumReported[flagKey] = variant
    rumAgent.callfunc("addFeatureFlagEvaluation", flagKey, variant)
end sub

' ----------------------------------------------------------------
' Forgets the flags reported to RUM when the active RUM view changes
' @param provider (object) the provider state
' @param viewId (dynamic) the identifier of the active RUM view
' ----------------------------------------------------------------
sub flagsProviderOnRumView(provider as object, viewId as dynamic)
    if (viewId <> provider.rumViewId)
        ' Flag keys can be any string, so the map is replaced instead of calling methods on it
        rumReported = {}
        rumReported.SetModeCaseSensitive()
        provider.rumViewId = viewId
        provider.rumReported = rumReported
    end if
end sub