' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/fileUtils.bs"
'import "pkg:/source/datadogSdk.bs"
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
' Saves the tracked session id in the registry, or clears it when empty
' @param sessionId (string) the tracked session id, or "" when the session is not tracked
' ----------------------------------------------------------------
sub saveLastSessionId(sessionId as string)
    section = CreateObject("roRegistrySection", "datadogroku")
    if (sessionId = "")
        ' Nothing to clear: skip the registry flush
        if (not section.Exists("lastSession"))
            return
        end if
        section.Delete("lastSession")
    else
        section.Write("lastSession", sessionId)
    end if
    section.Flush()
end sub

' ----------------------------------------------------------------
' Reads and clears the saved session id
' @return (string) the saved session id, or "" if none
' ----------------------------------------------------------------
function takeLastSessionId() as string
    section = CreateObject("roRegistrySection", "datadogroku")
    sessionId = section.Read("lastSession")
    if (sessionId <> "")
        section.Delete("lastSession")
        section.Flush()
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