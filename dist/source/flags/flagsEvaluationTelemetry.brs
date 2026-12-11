' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/flags/flagsPrecompute.bs"
'*****************************************************************
'* Feature Flags: aggregation of evaluations for evaluation telemetry.
'* Pure functions only, so they can be tested without a device.
'*****************************************************************

' ----------------------------------------------------------------
' @return (object) an empty aggregator
' ----------------------------------------------------------------
function flagsAggregatorCreate() as object
    aggregations = {}
    aggregations.SetModeCaseSensitive()
    hashes = {}
    hashes.SetModeCaseSensitive()
    return {
        aggregations: aggregations
        hashes: hashes
        hashCount: 0
    }
end function

' ----------------------------------------------------------------
' Records one evaluation, successful or not.
' @param aggregator (object) an aggregator created with flagsAggregatorCreate
' @param flagKey (string) the flag key
' @param assignment (dynamic) the assignment that was served, or invalid on error
' @param context (dynamic) the normalized evaluation context, or invalid if none is set
' @param errorCode (dynamic) the error code, or invalid on success
' @param observeFullEvaluationData (boolean) true if the response allows raw targeting keys and attributes
' @param nowMs (longinteger) the evaluation time in milliseconds since epoch
' @return (integer) the number of aggregations after this evaluation
' ----------------------------------------------------------------
function flagsAggregatorRecord(aggregator as object, flagKey as string, assignment as dynamic, context as dynamic, errorCode as dynamic, observeFullEvaluationData as boolean, nowMs as longinteger) as integer
    targetingKey = invalid
    attributes = invalid
    if (context <> invalid)
        targetingKey = flagsTelemetryTargetingKey(aggregator, context.targetingKey, observeFullEvaluationData)
        if (observeFullEvaluationData and flagsAaCount(context.attributes) > 0)
            attributes = context.attributes
        end if
    end if
    variantKey = invalid
    allocationKey = invalid
    features = {}
    if (assignment <> invalid and errorCode = invalid)
        variantKey = assignment.variationKey
        allocationKey = assignment.allocationKey
        features = flagsFeaturesForDestination(assignment.features, "EVALUATION")
    end if
    key = flagsSortedJson([
        flagKey
        variantKey
        allocationKey
        targetingKey
        errorCode
        attributes
        features
    ])
    existing = aggregator.aggregations[key]
    if (existing <> invalid)
        existing.evaluation_count = existing.evaluation_count + 1
        existing.last_evaluation = nowMs
        return aggregator.aggregations.count()
    end if
    runtimeDefaultUsed = (assignment = invalid or errorCode <> invalid or assignment.reason = "DEFAULT")
    row = {
        timestamp: nowMs
        flag: {
            key: flagKey
        }
        first_evaluation: nowMs
        last_evaluation: nowMs
        evaluation_count: 1
    }
    if (not runtimeDefaultUsed)
        row.variant = {
            key: variantKey
        }
        row.allocation = {
            key: allocationKey
        }
    else
        row.runtime_default_used = true
    end if
    if (targetingKey <> invalid)
        row.targeting_key = targetingKey
    end if
    if (errorCode <> invalid)
        row.error = {
            message: errorCode
        }
    end if
    if (attributes <> invalid)
        row.context = {
            evaluation: attributes
        }
    end if
    if (flagsAaCount(features) > 0)
        row.features = features
    end if
    aggregator.aggregations[key] = row
    return aggregator.aggregations.count()
end function

' ----------------------------------------------------------------
' Removes and returns every aggregated evaluation.
' @param aggregator (object) an aggregator created with flagsAggregatorCreate
' @return (object) an array of evaluation rows
' ----------------------------------------------------------------
function flagsAggregatorDrain(aggregator as object) as object
    rows = []
    for each key in aggregator.aggregations
        rows.push(aggregator.aggregations[key])
    end for
    aggregator.aggregations.Clear()
    return rows
end function

' ----------------------------------------------------------------
' Computes the targeting key sent in evaluation telemetry.
' Protected by default: `sha256_` and the lowercase hex SHA-256 of the UTF-8 bytes.
' An empty key stays empty.
' @param aggregator (object) an aggregator, used to cache the hashes
' @param targetingKey (string) the raw targeting key
' @param observeFullEvaluationData (boolean) true if the response allows raw targeting keys
' @return (string) the targeting key to send
' ----------------------------------------------------------------
function flagsTelemetryTargetingKey(aggregator as object, targetingKey as string, observeFullEvaluationData as boolean) as string
    if (observeFullEvaluationData or targetingKey = "")
        return targetingKey
    end if
    cached = aggregator.hashes[targetingKey]
    if (cached <> invalid)
        return cached
    end if
    hashed = "sha256_" + flagsSha256Hex(targetingKey)
    ' Targeting keys can be any string, so the cache is replaced instead of calling methods on it
    if (aggregator.hashCount >= 1000)
        hashes = {}
        hashes.SetModeCaseSensitive()
        aggregator.hashes = hashes
        aggregator.hashCount = 0
    end if
    aggregator.hashes[targetingKey] = hashed
    aggregator.hashCount = aggregator.hashCount + 1
    return hashed
end function

' ----------------------------------------------------------------
' @param value (string) a string
' @return (string) the lowercase hex SHA-256 digest of its UTF-8 bytes
' ----------------------------------------------------------------
function flagsSha256Hex(value as string) as string
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(value)
    digest = CreateObject("roEVPDigest")
    digest.Setup("sha256")
    return LCase(digest.Process(bytes))
end function

' ----------------------------------------------------------------
' Builds the JSON prefix of an evaluation telemetry batch.
' The batch is `{"context":{…},"flagEvaluations":[row,row,…]}`.
' @param service (string) the service
' @param env (string) the environment
' @param version (string) the application version
' @param applicationId (string) the RUM application ID, or ""
' @return (string) the batch prefix
' ----------------------------------------------------------------
function flagsEvaluationBatchPrefix(service as string, env as string, version as string, applicationId as string) as string
    context = {}
    if (service <> "")
        context.service = service
    end if
    if (env <> "")
        context.env = env
    end if
    if (version <> "")
        context.version = version
    end if
    if (applicationId <> "")
        context.rum = {
            application: {
                id: applicationId
            }
        }
    end if
    return "{" + FormatJson("context") + ":" + FormatJson(context) + "," + FormatJson("flagEvaluations") + ":["
end function