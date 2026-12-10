' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/fileUtils.bs"
' *****************************************************************
' * RumCrashReporterTask : a node capable of writing data to a file on disk
' *****************************************************************
'import "pkg:/source/rum/rumHelper.bs"

' ----------------------------------------------------------------
' Initialize the component
' ----------------------------------------------------------------
sub init()
    ddLogThread("RumCrashReporterTask.init()")
    m.top.functionName = "sendCrashReport"
end sub

' ----------------------------------------------------------------
' Reads the last known view event and send the crash report
' ----------------------------------------------------------------
sub sendCrashReport()
    ddLogThread("RumCrashReporterTask.sendCrashReport()")
    currentSessionlastViewEventFilePath = lastViewEventFilePath(m.top.instanceId)
    m.lastExitOrTerminationReason = m.top.lastExitOrTerminationReason
    ignoredExitEvents = (function(m)
            __bsConsequent = m.global.datadogIgnoredExitEvents
            if __bsConsequent <> invalid then
                return __bsConsequent
            else
                return []
            end if
        end function)(m)
    keep = true
    if (m.lastExitOrTerminationReason = "")
        ddLogInfo("Last exit status is empty, ignoring")
        keep = false
    else
        for each status in ignoredExitEvents
            if (m.lastExitOrTerminationReason = status)
                keep = false
                exit for
            end if
        end for
    end if
    if (keep)
        m.lastExitConsoleLog = m.top.lastExitConsoleLog
    else
        ddLogInfo("Last exit status " + m.lastExitOrTerminationReason + " is not a crash, ignoring")
    end if
    folderPath = trackFolderPath("rum")
    filenames = ListDir(folderPath)
    for each filename in filenames
        filePath = folderPath + "/" + filename
        ddLogVerbose("RumCrashReporterTask, checking file: " + filename)
        if (filePath = currentSessionlastViewEventFilePath)
            ddLogVerbose("Ignoring current session file: " + filename)
        else if (filename.Left(10) = "_last_view")
            ddLogVerbose("Found last view file " + filePath)
            if (keep)
                sendCrashReportFromViewEventFile(filePath)
            else
                closeActiveViewFromViewEventFile(filePath)
            end if
            ddLogVerbose("Deleting file " + filePath)
            DeleteFile(filePath)
        end if
    end for
    ddLogVerbose("RumCrashReporterTask, all checks done")
end sub

' ----------------------------------------------------------------
' Reads and parses the last known view event from the given path
' @param filepath (string) the path to the file holding the last known view event
' @return (dynamic) the parsed view event associative array, or invalid
' ----------------------------------------------------------------
function readLastViewEvent(filepath as string) as dynamic
    ddLogVerbose("Reading file " + filepath)
    lastViewEventJson = ReadAsciiFile(filepath)
    if (lastViewEventJson = "" or lastViewEventJson = invalid)
        ddLogWarning("The last known view is empty, ignoring")
        return invalid
    end if
    ddLogVerbose("Parsing event from " + filepath)
    lastViewEvent = ParseJson(lastViewEventJson)
    if (lastViewEvent = invalid or lastViewEvent._dd = invalid or lastViewEvent.view = invalid or lastViewEvent.date = invalid)
        ddLogError("The last view event is invalid")
        ddLogError(lastViewEventJson)
        return invalid
    end if
    return lastViewEvent
end function

' ----------------------------------------------------------------
' Sends an inactive view update if the view stored in the given path is still active
' @param filepath (string) the path to the file holding the last known view event
' ----------------------------------------------------------------
sub closeActiveViewFromViewEventFile(filepath as string)
    lastViewEvent = readLastViewEvent(filepath)
    if (lastViewEvent = invalid or lastViewEvent.view.is_active <> true)
        return
    end if
    lastViewEvent._dd.document_version = ((function(lastViewEvent)
            __bsConsequent = lastViewEvent._dd.document_version
            if __bsConsequent <> invalid then
                return __bsConsequent
            else
                return 0
            end if
        end function)(lastViewEvent)) + 1
    lastViewEvent.view.is_active = false
    ddLogInfo("RumCrashReporterTask, closing active view from previous session")
    m.top.writer.writeEvent = FormatJson(lastViewEvent)
end sub

' ----------------------------------------------------------------
' Sends a crash report linked to the view stored in the given path
' @param filepath (string) the path to the file holding the last known view event
' ----------------------------------------------------------------
sub sendCrashReportFromViewEventFile(filepath as string)
    lastViewEvent = readLastViewEvent(filepath)
    if (lastViewEvent = invalid)
        return
    end if
    timeSpentNs& = ((function(lastViewEvent)
            __bsConsequent = lastViewEvent.view.time_spent
            if __bsConsequent <> invalid then
                return __bsConsequent
            else
                return 0
            end if
        end function)(lastViewEvent)) + millisToNanos(100) ' 100 ms after last known timestamp
    timeSpentMs& = nanosToMillis(timeSpentNs&)
    timestamp& = timeSpentMs& + lastViewEvent.date
    crashEvent = {
        _dd: {
            format_version: 2
            session: {
                plan: 1
            }
        }
        application: {
            id: lastViewEvent.application.id
        }
        context: lastViewEvent.context
        date: timestamp&
        device: lastViewEvent.device
        os: lastViewEvent.os
        error: {
            id: CreateObject("roDeviceInfo").GetRandomUUID()
            is_crash: true
            message: "Channel stopped unexpectedly"
            source: "source"
            source_type: agentSource()
            stack: m.lastExitConsoleLog
            type: m.lastExitOrTerminationReason
        }
        service: lastViewEvent.service
        session: {
            has_replay: false
            id: lastViewEvent.session.id
            type: "user"
        }
        source: agentSource()
        type: "error"
        usr: lastViewEvent.usr
        version: lastViewEvent.version
        view: {
            id: lastViewEvent.view.id
            url: lastViewEvent.view.url
            name: lastViewEvent.view.name
        }
    }
    ddLogInfo("RumCrashReporterTask, writing crash")
    m.top.writer.writeEvent = FormatJson(crashEvent)
    sleep(50)
    lastViewEvent._dd.document_version = ((function(lastViewEvent)
            __bsConsequent = lastViewEvent._dd.document_version
            if __bsConsequent <> invalid then
                return __bsConsequent
            else
                return 0
            end if
        end function)(lastViewEvent)) + 1
    lastViewEvent.view.error = {
        count: ((function(lastViewEvent)
                __bsConsequent = lastViewEvent.view.error.count
                if __bsConsequent <> invalid then
                    return __bsConsequent
                else
                    return 0
                end if
            end function)(lastViewEvent)) + 1
    }
    lastViewEvent.view.crash = {
        count: 1
    }
    lastViewEvent.view.time_spent = timeSpentNs&
    lastViewEvent.view.is_active = false
    ddLogInfo("RumCrashReporterTask, writing view update")
    m.top.writer.writeEvent = FormatJson(lastViewEvent)
end sub