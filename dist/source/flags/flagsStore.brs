' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/fileUtils.bs"
'import "pkg:/source/internalLogger.bs"
'import "pkg:/source/flags/flagsConfiguration.bs"
'import "pkg:/source/flags/flagsPrecompute.bs"
'import "pkg:/source/flags/flagsEvaluationTelemetry.bs"
'*****************************************************************
'* Feature Flags: snapshot serialization and the on-disk snapshot cache.
'* A snapshot holds the assignments of one client: flags, context,
'* request date and flag selection.
'*****************************************************************

' ----------------------------------------------------------------
' @param clientName (string) the name of the flags client
' @return (string) the path of the cached snapshot of the client
' ----------------------------------------------------------------
function flagsStorePath(clientName as string) as string
    return flagsStoreFolder() + "/" + clientName + ".json"
end function

' ----------------------------------------------------------------
' @return (string) the folder of the cached snapshots
' ----------------------------------------------------------------
function flagsStoreFolder() as string
    return "cachefs:/datadog/flags/v1"
end function

' ----------------------------------------------------------------
' @param site (string) the Datadog site
' @param env (string) the environment
' @param clientToken (string) the client token
' @return (string) a digest that identifies the origin of a snapshot
' ----------------------------------------------------------------
function flagsStoreScope(site as string, env as string, clientToken as string) as string
    return flagsSha256Hex(FormatJson([
        site
        env
        clientToken
    ]))
end function

' ----------------------------------------------------------------
' Serializes a snapshot to JSON.
' @param snapshot (object) the snapshot ({flags, context, requestDate, selection, observeFullEvaluationData})
' @param scope (string) the digest that identifies the origin of the snapshot
' @return (string) the JSON string
' ----------------------------------------------------------------
function flagsSerializeSnapshot(snapshot as object, scope as string) as string
    flags = {}
    flags.SetModeCaseSensitive()
    for each flagKey in snapshot.flags
        assignment = snapshot.flags[flagKey]
        stored = {
            allocationKey: assignment.allocationKey
            variationKey: assignment.variationKey
            variationType: assignment.variationType
            reason: assignment.reason
            doLog: assignment.doLog
        }
        if (assignment.variationValue <> invalid)
            stored["variationValue"] = assignment.variationValue
        end if
        if (assignment.serialId <> invalid)
            stored["serialId"] = assignment.serialId
        end if
        if (assignment.features.count() > 0)
            stored["features"] = assignment.features
        end if
        flags[flagKey] = stored
    end for
    stored = {
        version: 1
        scope: scope
        context: {
            targetingKey: snapshot.context.targetingKey
            attributes: snapshot.context.attributes
        }
        requestDate: snapshot.requestDate
        observeFullEvaluationData: snapshot.observeFullEvaluationData
        flags: flags
    }
    if (snapshot.selection <> invalid)
        stored["selection"] = snapshot.selection
    end if
    return FormatJson(stored)
end function

' ----------------------------------------------------------------
' Deserializes a snapshot.
' @param json (string) the JSON string
' @param scope (dynamic) the expected scope, or invalid to accept any scope
' @param selection (dynamic) the expected canonical flag selection, or invalid for none
' @return (dynamic) the snapshot, or invalid if the JSON is malformed or the scope or selection differ
' ----------------------------------------------------------------
function flagsDeserializeSnapshot(json as string, scope as dynamic, selection as dynamic) as dynamic
    stored = ParseJson(json)
    if (GetInterface(stored, "ifAssociativeArray") = invalid or stored.version <> 1)
        return invalid
    end if
    if (scope <> invalid and stored.scope <> scope)
        ddLogInfo("Ignoring cached flags from another site, environment or client token.")
        return invalid
    end if
    if (not flagsSelectionsEqual(stored.selection, selection))
        ddLogInfo("Ignoring cached flags fetched with another flag selection.")
        return invalid
    end if
    context = flagsNormalizeContext(stored.context)
    if (context = invalid or GetInterface(stored.flags, "ifAssociativeArray") = invalid or not flagsIsNumber(stored.requestDate))
        return invalid
    end if
    requestDate& = stored.requestDate
    return {
        flags: flagsParseAssignments(stored.flags)
        context: {
            targetingKey: context.targetingKey
            attributes: context.attributes
        }
        requestDate: requestDate&
        selection: selection
        observeFullEvaluationData: (stored.observeFullEvaluationData = true)
        cached: false
        errorCode: invalid
    }
end function

' ----------------------------------------------------------------
' Writes a serialized snapshot to the cache.
' A snapshot over the size limit is not written, and the previous one is deleted.
' @param clientName (string) the name of the flags client
' @param json (string) the serialized snapshot
' @return (boolean) true if the snapshot was written
' ----------------------------------------------------------------
function flagsStoreWrite(clientName as string, json as string) as boolean
    path = flagsStorePath(clientName)
    if (flagsUtf8Length(json) > flagsMaxStoreSize())
        ddLogWarning("The flags snapshot is too large to be cached.")
        DeleteFile(path)
        return false
    end if
    if (not mkDirs(flagsStoreFolder()))
        return false
    end if
    return WriteAsciiFile(path, json)
end function

' ----------------------------------------------------------------
' @param clientName (string) the name of the flags client
' @return (string) the serialized snapshot, or "" if none is cached
' ----------------------------------------------------------------
function flagsStoreRead(clientName as string) as string
    path = flagsStorePath(clientName)
    fileSystem = CreateObject("roFileSystem")
    if (not fileSystem.Exists(path))
        return ""
    end if
    stat = fileSystem.Stat(path)
    if (stat <> invalid and stat.size <> invalid and stat.size > flagsMaxStoreSize())
        DeleteFile(path)
        return ""
    end if
    return ReadAsciiFile(path)
end function