' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/datadogSdk.bs"
'import "pkg:/source/internalLogger.bs"
'import "pkg:/source/flags/flagsConfiguration.bs"

' ----------------------------------------------------------------
' Initializes the feature flags client, published as `global.datadogFlagsClient`.
' It works with or without RUM: call it before or after `initialize`.
' @param configuration (object) an Associative Array with the following fields
'  - clientToken (string) the token used to fetch flags and upload data to Datadog
'  - site (string) the site to use (one of "us1", "us3", "us5", "eu1", "ap1", "ap2", "uk1", "staging")
'  - env (string) the name of the environment of the flags
'  - service (string, optional) the name of the service (defaults to the channel's title)
'  - version (string, optional) the version of the channel (defaults to the channel's version)
'  - applicationId (string, optional) the RUM application ID (defaults to the one given to `initialize`)
'  - initializationTimeout (integer, optional) the time in milliseconds the first setEvaluationContext
'     waits before it fails with "initializationTimedOut" (default is 5000, 0 disables it)
'  - trackExposures (boolean, optional) send exposure events for experiments (default is true)
'  - trackEvaluations (boolean, optional) send aggregated evaluation events (default is true)
'  - rumIntegrationEnabled (boolean, optional) add the evaluated flags to the active RUM view (default is true)
'  - evaluationFlushInterval (double, optional) seconds between evaluation flushes, from 1 to 60 (default is 10)
'  - flagSelection (object, optional) {tags, keyPatterns}: load only the flags with one of the tags,
'     or a key that matches one of the patterns (`*` matches any characters)
'  - staleAfter (double, optional) the age in seconds after which assignments are served with reason "STALE"
'  - expireAfter (double, optional) the age in seconds after which assignments are no longer served
'  - customFlagsEndpoint (string, optional) the full URL used to fetch assignments, for example a proxy
'  - customFlagsHeaders (object, optional) headers sent only to the customFlagsEndpoint
'  - customExposureEndpoint (string, optional) the full URL used to upload exposure events
'  - customEvaluationEndpoint (string, optional) the full URL used to upload evaluation events
' @param global (object) the global node available from any node in the scenegraph
' ----------------------------------------------------------------
sub initializeFlags(configuration as object, global as object)
    ddLogThread("initializeFlags")
    if (global.datadogFlagsClient <> invalid)
        ddLogWarning("The feature flags client is already initialized.")
        return
    end if
    if (configuration = invalid or configuration.clientToken = invalid or configuration.clientToken = "")
        ddLogError("Trying to initialize Datadog feature flags without a Client Token, please check your configuration.")
        return
    end if
    datadogUploader = global.datadogUploader
    if (datadogUploader = invalid)
        candidate = CreateObject("roSGNode", "MultiTrackUploaderTask")
        candidate.clientToken = configuration.clientToken
        datadogUploader = publishGlobalSingleton(global, "datadogUploader", candidate)
        if (candidate.isSameNode(datadogUploader))
            ddLogInfo("No uploader found, starting a new one")
            datadogUploader.control = "RUN"
        end if
    end if
    normalized = flagsNormalizeConfiguration(configuration)
    if (normalized.service = "")
        normalized.service = channelServiceName()
    end if
    if (normalized.version = "")
        normalized.version = channelVersion()
    end if
    if (normalized.applicationId = "" and global.datadogRumContext <> invalid)
        normalized.applicationId = (function(global)
                __bsConsequent = global.datadogRumContext.applicationId
                if __bsConsequent <> invalid then
                    return __bsConsequent
                else
                    return ""
                end if
            end function)(global)
    end if
    agent = CreateObject("roSGNode", "FlagsAgent")
    agent.setFields({
        configuration: normalized
        uploader: datadogUploader
    })
    client = CreateObject("roSGNode", "FlagsClient")
    flagsClient = publishGlobalSingleton(global, "datadogFlagsClient", client)
    if (client.isSameNode(flagsClient))
        ddLogInfo("No feature flags client found, starting a new one")
        agent.control = "RUN"
        flagsClient.callfunc("setup", agent)
    else
        ddLogVerbose("Another feature flags client was registered concurrently; discarding this candidate")
    end if
end sub