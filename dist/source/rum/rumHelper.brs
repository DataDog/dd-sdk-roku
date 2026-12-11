' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/fileUtils.bs"
'import "pkg:/source/datadogSdk.bs"
'import "pkg:/source/internalLogger.bs"
'*****************************************************************
'* Utilities to inspect RUM events
'*****************************************************************

' ----------------------------------------------------------------
' Verifies if the given resource object is valid
' @param resource (object) the resource object
' @return (boolean) whether the resource object is valid
' ----------------------------------------------------------------
function isValidResource(resource as object) as boolean
    status = resource.status
    if (status = "ok" or status = "" or status = invalid)
        return (resource.url <> invalid and resource.transferTime <> invalid)
    end if
    return false
end function

' ----------------------------------------------------------------
' Computes the path the the copy of the last view event
' @param instanceId (string) the current SDK instance id (renewed
' at every initialization)
' @return (string) the file path where the event should be stored
' ----------------------------------------------------------------
function lastViewEventFilePath(instanceId as string) as string
    folderPath = trackFolderPath("rum")
    return folderPath + "/_last_view_" + instanceId
end function

' ----------------------------------------------------------------
' Merges two associative arrays into one. If a key is shared between them,
' the second object's value will override the first's.
' @param globalContext (object) an associative array
' @param localContext (object) an associative array
' @return (object) an associative array merging both inputs
' ----------------------------------------------------------------
function mergeContext(globalContext as object, localContext as object) as object
    mergedContext = {}
    mergedContext.append(globalContext)
    mergedContext.append(localContext)
    return mergedContext
end function
' ----------------------------------------------------------------
' Last session fallback
'
' Roku drops cachefs data when system memory runs low ("If the system memory reaches a specific
' threshold, data stored in cachefs will be dropped"), and a system out-of-memory exit
' (EXIT_OUT_OF_MEMORY) is exactly such a moment. The _last_view file lives in cachefs, so after
' that kind of exit the crash reporter finds nothing and the crash is never reported. The tracked
' session id is therefore also kept in the registry (one key, written once per session), and the
' next launch builds a stand-in last view for it when no _last_view file survived.
' ----------------------------------------------------------------

' ----------------------------------------------------------------
' Resolves the Roku channel id for namespacing the persisted session record.
' When channelId is omitted (invalid), reads CreateObject("roAppInfo").GetID().
' Returns "" if channel identity is unavailable or blank.
' @param channelId (dynamic) optional explicit channel id (primarily for testing)
' @return (string) the trimmed channel id, or "" if unavailable
' ----------------------------------------------------------------
function resolveLastSessionChannelId(channelId = invalid as dynamic) as string
    resolvedChannelId = channelId
    if (resolvedChannelId = invalid)
        appInfo = CreateObject("roAppInfo")
        if (appInfo = invalid)
            return ""
        end if
        resolvedChannelId = appInfo.GetID()
    end if
    if (GetInterface(resolvedChannelId, "ifString") = invalid)
        return ""
    end if
    return resolvedChannelId.Trim()
end function

' ----------------------------------------------------------------
' Computes the registry key used to store the last tracked session id,
' namespaced by both Roku channel id and RUM applicationId so channels
' sharing a developer key cannot collide, read, or delete each other's record.
' Rejects blank or oversized (> 128 char) ids to protect Roku's shared registry quota.
' @param applicationId (string) the RUM application id
' @param channelId (dynamic) optional explicit channel id (defaults to roAppInfo.GetID())
' @return (string) the namespaced registry key, or "" if either id is missing or oversized
' ----------------------------------------------------------------
function lastSessionRegistryKey(applicationId as string, channelId = invalid as dynamic) as string
    maxIdLength = 128
    if (GetInterface(applicationId, "ifString") = invalid)
        return ""
    end if
    trimmedAppId = applicationId.Trim()
    resolvedChannelId = resolveLastSessionChannelId(channelId)
    if (trimmedAppId = "" or resolvedChannelId = "")
        return ""
    end if
    if (trimmedAppId.Len() > maxIdLength or resolvedChannelId.Len() > maxIdLength)
        return ""
    end if
    return "lastSession_" + resolvedChannelId.Len().toStr() + "_" + resolvedChannelId + "_" + trimmedAppId
end function

' ----------------------------------------------------------------
' Parses a persisted last-session registry payload and verifies that its
' embedded channelId and applicationId match the expected identity.
' @param rawRecord (string) raw value read from roRegistrySection
' @param applicationId (string) expected trimmed RUM application id
' @param channelId (string) expected trimmed Roku channel id
' @return (dynamic) the matching sessionId string, or invalid if malformed or mismatched
' ----------------------------------------------------------------
function parseLastSessionRecord(rawRecord as string, applicationId as string, channelId as string) as dynamic
    maxIdLength = 128
    if (rawRecord = "")
        return invalid
    end if
    record = ParseJson(rawRecord)
    if (type(record) <> "roAssociativeArray")
        return invalid
    end if
    if (GetInterface(record.sessionId, "ifString") = invalid or record.sessionId = "" or record.sessionId.Len() > maxIdLength)
        return invalid
    end if
    if (GetInterface(record.applicationId, "ifString") = invalid or record.applicationId <> applicationId)
        return invalid
    end if
    if (GetInterface(record.channelId, "ifString") = invalid or record.channelId <> channelId)
        return invalid
    end if
    return record.sessionId
end function

' ----------------------------------------------------------------
' Non-destructively reads the saved session id for the given channel and
' application, validating the stored identity.
' @param applicationId (string) the RUM application id
' @param channelId (dynamic) optional explicit channel id (defaults to roAppInfo.GetID())
' @return (string) the saved session id, or "" if none or identity does not match
' ----------------------------------------------------------------
function readLastSessionId(applicationId as string, channelId = invalid as dynamic) as string
    if (GetInterface(applicationId, "ifString") = invalid)
        return ""
    end if
    trimmedAppId = applicationId.Trim()
    resolvedChannelId = resolveLastSessionChannelId(channelId)
    key = lastSessionRegistryKey(trimmedAppId, resolvedChannelId)
    if (key = "")
        return ""
    end if
    section = CreateObject("roRegistrySection", "datadogroku")
    if (section = invalid)
        return ""
    end if
    sessionId = parseLastSessionRecord(section.Read(key), trimmedAppId, resolvedChannelId)
    if (sessionId = invalid)
        return ""
    end if
    return sessionId
end function

' ----------------------------------------------------------------
' Logs a warning and reports SDK-internal error telemetry for registry I/O failures.
' Called on error paths only so normal operation incurs zero Render-thread rendezvous.
' @param message (string) static diagnostic message without raw identifiers
' ----------------------------------------------------------------
sub reportLastSessionRegistryError(message as string)
    ddLogWarning(message)
    if (m.global <> invalid and m.global.datadogRumAgent <> invalid)
        m.global.datadogRumAgent.callfunc("addErrorTelemetry", {
            number: 0
            message: message
            backtrace: []
        })
    end if
end sub

' ----------------------------------------------------------------
' Saves the tracked session id in the registry under a channel- and
' application-namespaced key, or clears it when empty.
' No-op when applicationId or channelId is missing, blank, or oversized.
' @param sessionId (string) the tracked session id, or "" when the session is not tracked
' @param applicationId (string) the RUM application id
' @param channelId (dynamic) optional explicit channel id (defaults to roAppInfo.GetID())
' ----------------------------------------------------------------
sub saveLastSessionId(sessionId as string, applicationId as string, channelId = invalid as dynamic)
    maxIdLength = 128
    if (GetInterface(sessionId, "ifString") = invalid or GetInterface(applicationId, "ifString") = invalid)
        return
    end if
    if (sessionId.Len() > maxIdLength)
        ddLogWarning("RumHelper: skipping last-session registry write because session id exceeds maximum length")
        return
    end if
    trimmedAppId = applicationId.Trim()
    resolvedChannelId = resolveLastSessionChannelId(channelId)
    key = lastSessionRegistryKey(trimmedAppId, resolvedChannelId)
    if (key = "")
        return
    end if
    section = CreateObject("roRegistrySection", "datadogroku")
    if (section = invalid)
        return
    end if
    if (sessionId = "")
        ' Nothing to clear: skip the registry flush
        if (not section.Exists(key))
            return
        end if
        ' Guard against deleting a record whose stored identity does not match
        if (parseLastSessionRecord(section.Read(key), trimmedAppId, resolvedChannelId) = invalid)
            return
        end if
        if (not section.Delete(key))
            reportLastSessionRegistryError("RumHelper: failed to delete last-session registry entry")
            return
        end if
    else
        record = FormatJson({
            sessionId: sessionId
            applicationId: trimmedAppId
            channelId: resolvedChannelId
        })
        if (not section.Write(key, record))
            reportLastSessionRegistryError("RumHelper: failed to write last-session registry entry")
            return
        end if
    end if
    if (not section.Flush())
        reportLastSessionRegistryError("RumHelper: failed to flush last-session registry section")
    end if
end sub

' ----------------------------------------------------------------
' Reads and clears the saved session id for the given channel and application,
' validating the stored identity before consuming the record.
' @param applicationId (string) the RUM application id
' @param channelId (dynamic) optional explicit channel id (defaults to roAppInfo.GetID())
' @return (string) the saved session id, or "" if none or identity does not match
' ----------------------------------------------------------------
function takeLastSessionId(applicationId as string, channelId = invalid as dynamic) as string
    if (GetInterface(applicationId, "ifString") = invalid)
        return ""
    end if
    trimmedAppId = applicationId.Trim()
    resolvedChannelId = resolveLastSessionChannelId(channelId)
    key = lastSessionRegistryKey(trimmedAppId, resolvedChannelId)
    if (key = "")
        return ""
    end if
    section = CreateObject("roRegistrySection", "datadogroku")
    if (section = invalid)
        return ""
    end if
    sessionId = parseLastSessionRecord(section.Read(key), trimmedAppId, resolvedChannelId)
    if (sessionId = invalid)
        return ""
    end if
    if (section.Delete(key))
        if (not section.Flush())
            reportLastSessionRegistryError("RumHelper: failed to flush last-session registry section after take")
        end if
    else
        reportLastSessionRegistryError("RumHelper: failed to delete last-session registry entry on take")
    end if
    return sessionId
end function

' ----------------------------------------------------------------
' Builds a stand-in last view event for a session whose _last_view file did not survive: a new,
' empty "ApplicationLaunch" view in that session, dated so the crash reporter lands the crash on
' the exit time (it adds view.time_spent + 100 ms to the view date)
' @param sessionId (string) the saved session id
' @param exitTimestamp (string) roAppManager.GetLastExitInfo().timestamp, ISO 8601 UTC
' @param fields (object) applicationId, service, version, deviceName, deviceModel, osVersion,
' osVersionMajor and usr
' @return (object) the view event, or invalid without a session id or a valid exit time
' ----------------------------------------------------------------
function fallbackLastViewEvent(sessionId as string, exitTimestamp as string, fields as object) as object
    if (sessionId = "" or exitTimestamp = "")
        return invalid
    end if
    exitDate = CreateObject("roDateTime")
    exitDate.FromSeconds(0)
    exitDate.FromISO8601String(exitTimestamp)
    if (exitDate.AsSeconds() <= 0)
        return invalid
    end if
    return {
        _dd: {
            format_version: 2
            session: {
                plan: 1
            }
            document_version: 1
        }
        application: {
            id: fields.applicationId
        }
        context: {}
        date: exitDate.AsSeconds() * 1000& - 100
        device: {
            type: "tv"
            name: fields.deviceName
            model: fields.deviceModel
            brand: "Roku"
        }
        os: {
            name: "Roku"
            version: fields.osVersion
            version_major: fields.osVersionMajor
        }
        service: fields.service
        session: {
            has_replay: false
            id: sessionId
            type: "user"
        }
        source: agentSource()
        type: "view"
        usr: fields.usr
        version: fields.version
        view: {
            id: CreateObject("roDeviceInfo").GetRandomUUID()
            url: "ApplicationLaunch"
            name: "ApplicationLaunch"
            time_spent: 0
            is_active: false
            action: {
                count: 0
            }
            crash: {
                count: 0
            }
            error: {
                count: 0
            }
            resource: {
                count: 0
            }
        }
    }
end function