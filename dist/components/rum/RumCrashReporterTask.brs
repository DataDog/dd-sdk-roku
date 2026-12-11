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
    fields = m.top.getFields()
    m.writer = fields.writer
    currentSessionlastViewEventFilePath = lastViewEventFilePath(fields.instanceId)
    m.lastExitOrTerminationReason = fields.lastExitOrTerminationReason
    fallbackLastViewEventJson = (function(fields)
            __bsConsequent = fields.fallbackLastViewEventJson
            if __bsConsequent <> invalid then
                return __bsConsequent
            else
                return ""
            end if
        end function)(fields)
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
        m.lastExitConsoleLog = fields.lastExitConsoleLog
    else
        ddLogInfo("Last exit status " + m.lastExitOrTerminationReason + " is not a crash, ignoring")
    end if
    folderPath = trackFolderPath("rum")
    filenames = ListDir(folderPath)
    reportedFromFile = false
    for each filename in filenames
        filePath = folderPath + "/" + filename
        ddLogVerbose("RumCrashReporterTask, checking file: " + filename)
        if (filePath = currentSessionlastViewEventFilePath)
            ddLogVerbose("Ignoring current session file: " + filename)
        else if (filename.Left(10) = "_last_view")
            ' TODO(RUM-20883): Close persisted active views on ignored or empty channel exits.
            if (keep)
                ddLogVerbose("Found last view file " + filePath)
                if (sendCrashReportFromViewEventFile(filePath))
                    reportedFromFile = true
                end if
            end if
            ddLogVerbose("Deleting file " + filePath)
            DeleteFile(filePath)
        end if
    end for
    if (keep and not reportedFromFile and fallbackLastViewEventJson <> "")
        ddLogVerbose("No valid last view file reported, using fallback last view event")
        sendCrashReportFromViewEventJson(fallbackLastViewEventJson)
    end if
    ddLogVerbose("RumCrashReporterTask, all checks done")
end sub

' ----------------------------------------------------------------
' Sends a crash report linked to the view stored in the given path
' @param filepath (string) the path to the file holding the last known view event
' @return (boolean) true if a valid last view event was reported, false otherwise
' ----------------------------------------------------------------
function sendCrashReportFromViewEventFile(filepath as string) as boolean
    ddLogVerbose("Reading file " + filepath)
    lastViewEventJson = ReadAsciiFile(filepath)
    return sendCrashReportFromViewEventJson(lastViewEventJson)
end function

' ----------------------------------------------------------------
' Sends a crash report linked to the serialized last view event JSON
' @param lastViewEventJson (string) serialized RUM view event JSON
' @return (boolean) true if a valid last view event was reported, false otherwise
' ----------------------------------------------------------------
function sendCrashReportFromViewEventJson(lastViewEventJson as string) as boolean
    if (lastViewEventJson = "" or lastViewEventJson = invalid)
        ddLogWarning("A crash was detected but the last known view is empty, ignoring")
        return false
    end if
    ddLogVerbose("Parsing last view event")
    lastViewEvent = ParseJson(lastViewEventJson)
    if (not isValidLastViewEvent(lastViewEvent))
        ddLogError("A crash was detected but the last view event is invalid")
        ddLogError(lastViewEventJson)
        return false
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
    m.writer.writeEvent = FormatJson(crashEvent)
    sleep(50)
    docVersion = 0
    if (isNumericValue(lastViewEvent._dd.document_version))
        docVersion = lastViewEvent._dd.document_version
    end if
    lastViewEvent._dd.document_version = docVersion + 1
    errorCount = 0
    if (GetInterface(lastViewEvent.view.error, "ifAssociativeArray") <> invalid and isNumericValue(lastViewEvent.view.error.count))
        errorCount = lastViewEvent.view.error.count
    end if
    lastViewEvent.view.error = {
        count: errorCount + 1
    }
    lastViewEvent.view.crash = {
        count: 1
    }
    lastViewEvent.view.time_spent = timeSpentNs&
    lastViewEvent.view.is_active = false
    ddLogInfo("RumCrashReporterTask, writing view update")
    m.writer.writeEvent = FormatJson(lastViewEvent)
    return true
end function

' ----------------------------------------------------------------
' Checks whether a value is a BrightScript numeric type
' @param value (dynamic) the value to check
' @return (boolean) true if value is an int, long int, float, or double
' ----------------------------------------------------------------
function isNumericValue(value as dynamic) as boolean
    if (value = invalid)
        return false
    end if
    return GetInterface(value, "ifInt") <> invalid or GetInterface(value, "ifLongInt") <> invalid or GetInterface(value, "ifDouble") <> invalid or GetInterface(value, "ifFloat") <> invalid
end function

' ----------------------------------------------------------------
' Checks whether a value is a non-empty BrightScript string
' @param value (dynamic) the value to check
' @return (boolean) true if value is a non-empty string
' ----------------------------------------------------------------
function isNonEmptyString(value as dynamic) as boolean
    return GetInterface(value, "ifString") <> invalid and value <> ""
end function

' ----------------------------------------------------------------
' Validates the shape, attribution IDs, and numeric fields of a parsed
' last view event before accessing nested fields or performing arithmetic
' @param lastViewEvent (dynamic) parsed JSON object
' @return (boolean) true if valid for crash report generation
' ----------------------------------------------------------------
function isValidLastViewEvent(lastViewEvent as dynamic) as boolean
    if (GetInterface(lastViewEvent, "ifAssociativeArray") = invalid)
        return false
    end if
    if (GetInterface(lastViewEvent._dd, "ifAssociativeArray") = invalid or GetInterface(lastViewEvent.view, "ifAssociativeArray") = invalid or GetInterface(lastViewEvent.application, "ifAssociativeArray") = invalid or GetInterface(lastViewEvent.session, "ifAssociativeArray") = invalid)
        return false
    end if
    if (not isNonEmptyString(lastViewEvent.application.id) or not isNonEmptyString(lastViewEvent.session.id) or not isNonEmptyString(lastViewEvent.view.id))
        return false
    end if
    if (not isNumericValue(lastViewEvent.date))
        return false
    end if
    if (lastViewEvent.view.time_spent <> invalid and not isNumericValue(lastViewEvent.view.time_spent))
        return false
    end if
    return true
end function