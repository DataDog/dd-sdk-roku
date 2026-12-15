' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/internalLogger.bs"
'*****************************************************************
'* Feature Flags: configuration, constants and endpoints.
'* Pure functions only, so they can be tested without a device.
'*****************************************************************
' ----------------------------------------------------------------
' The states of a flags client
' ----------------------------------------------------------------

' ----------------------------------------------------------------
' The provider events published by a flags client
' ----------------------------------------------------------------

' ----------------------------------------------------------------
' The OpenFeature error codes returned in evaluation details
' ----------------------------------------------------------------

' ----------------------------------------------------------------
' The evaluation reasons the SDK sets itself (other reasons come from the server)
' ----------------------------------------------------------------

' ----------------------------------------------------------------
' The value types that a typed getter requests
' ----------------------------------------------------------------

' ----------------------------------------------------------------
' The errors reported by setEvaluationContext
' ----------------------------------------------------------------


' ----------------------------------------------------------------
' @return (string) the SDK name sent in precompute requests
' ----------------------------------------------------------------
function flagsSdkName() as string
    return "dd-sdk-roku"
end function

' ----------------------------------------------------------------
' @return (integer) the default initialization timeout in milliseconds
' ----------------------------------------------------------------
function flagsDefaultInitializationTimeoutMs() as integer
    return 5000
end function

' ----------------------------------------------------------------
' @return (integer) the number of entries in the exposure deduplication cache
' ----------------------------------------------------------------
function flagsExposureCacheCapacity() as integer
    return 5000
end function

' ----------------------------------------------------------------
' @return (integer) the number of aggregated evaluations that triggers a flush
' ----------------------------------------------------------------
function flagsMaxAggregations() as integer
    return 1000
end function

' ----------------------------------------------------------------
' @return (integer) the largest flags snapshot (in bytes) written to the cache
' ----------------------------------------------------------------
function flagsMaxStoreSize() as integer
    return 262144 ' 256 KiB
end function

' ----------------------------------------------------------------
' @param site (string) the Datadog site (one of "us1", "us3", "us5", "eu1", "ap1", "ap2", "uk1", "staging")
' @return (string) the base URL of the flags CDN for the site, or "" for an unsupported site
' ----------------------------------------------------------------
function flagsCdnEndpoint(site as string) as string
    endpoints = {
        us1: "https://compute.ff-cdn.datadoghq.com"
        us3: "https://compute.ff-cdn.us3.datadoghq.com"
        us5: "https://compute.ff-cdn.us5.datadoghq.com"
        eu1: "https://compute.ff-cdn.datadoghq.eu"
        ap1: "https://compute.ff-cdn.ap1.datadoghq.com"
        ap2: "https://compute.ff-cdn.ap2.datadoghq.com"
        uk1: "https://compute.ff-cdn.uk1.datadoghq.com"
        staging: "https://compute.ff-cdn.datad0g.com"
    }
    endpoint = endpoints[site]
    if (endpoint = invalid)
        ddLogError("Feature flags are not supported on site " + site)
        return ""
    end if
    return endpoint
end function

' ----------------------------------------------------------------
' @param site (string) the Datadog site
' @return (string) the precompute assignments URL for the site, or "" for an unsupported site
' ----------------------------------------------------------------
function flagsAssignmentsUrl(site as string) as string
    endpoint = flagsCdnEndpoint(site)
    if (endpoint = "")
        return ""
    end if
    return endpoint + "/precompute-assignments"
end function

' ----------------------------------------------------------------
' Normalizes the configuration given to initializeFlags.
' Missing values get their default value, and out-of-range values are clamped.
' @param configuration (object) the configuration given by the customer
' @return (object) the normalized configuration
' ----------------------------------------------------------------
function flagsNormalizeConfiguration(configuration as object) as object
    flushInterval = flagsNumberOrDefault(configuration.evaluationFlushInterval, 10)
    if (flushInterval < 1)
        flushInterval = 1
    else if (flushInterval > 60)
        flushInterval = 60
    end if
    initializationTimeoutMs = flagsNumberOrDefault(configuration.initializationTimeout, flagsDefaultInitializationTimeoutMs())
    if (initializationTimeoutMs < 0)
        initializationTimeoutMs = 0
    end if
    staleAfter = flagsOptionalDuration(configuration.staleAfter)
    expireAfter = flagsOptionalDuration(configuration.expireAfter)
    if (staleAfter <> invalid and expireAfter <> invalid and staleAfter >= expireAfter)
        ddLogWarning("Feature flags staleAfter must be less than expireAfter; ignoring staleAfter.")
        staleAfter = invalid
    end if
    customFlagsHeaders = {}
    if (GetInterface(configuration.customFlagsHeaders, "ifAssociativeArray") <> invalid)
        for each name in configuration.customFlagsHeaders
            value = configuration.customFlagsHeaders[name]
            if (LCase(name) = "dd-assignment-token")
                ddLogWarning("Ignoring the custom DD-Assignment-Token header; use the dd_assignment_token context attribute.")
            else if (GetInterface(value, "ifString") <> invalid)
                customFlagsHeaders[name] = value
            end if
        end for
    end if
    return {
        clientToken: flagsStringOrDefault(configuration.clientToken, "")
        site: flagsStringOrDefault(configuration.site, "us1")
        env: flagsStringOrDefault(configuration.env, "")
        service: flagsStringOrDefault(configuration.service, "")
        version: flagsStringOrDefault(configuration.version, "")
        applicationId: flagsStringOrDefault(configuration.applicationId, "")
        initializationTimeoutMs: Int(initializationTimeoutMs)
        trackExposures: flagsBooleanOrDefault(configuration.trackExposures, true)
        trackEvaluations: flagsBooleanOrDefault(configuration.trackEvaluations, true)
        rumIntegrationEnabled: flagsBooleanOrDefault(configuration.rumIntegrationEnabled, true)
        evaluationFlushIntervalMs: Int(flushInterval * 1000)
        flagSelection: flagsCanonicalizeSelection(configuration.flagSelection)
        staleAfterMs: flagsSecondsToMillis(staleAfter)
        expireAfterMs: flagsSecondsToMillis(expireAfter)
        customFlagsEndpoint: flagsStringOrDefault(configuration.customFlagsEndpoint, "")
        customFlagsHeaders: customFlagsHeaders
        customExposureEndpoint: flagsStringOrDefault(configuration.customExposureEndpoint, "")
        customEvaluationEndpoint: flagsStringOrDefault(configuration.customEvaluationEndpoint, "")
    }
end function

' ----------------------------------------------------------------
' Canonicalizes a flag selection: values are trimmed, deduplicated and sorted.
' A selection over a limit (31 values per list, 200 UTF-8 bytes per value) is not sent.
' @param selection (dynamic) an associative array with optional `tags` and `keyPatterns` string arrays
' @return (dynamic) the canonical selection ({tags, keyPatterns}), or invalid to load every flag
' ----------------------------------------------------------------
function flagsCanonicalizeSelection(selection as dynamic) as dynamic
    if (selection = invalid)
        return invalid
    end if
    if (GetInterface(selection, "ifAssociativeArray") = invalid)
        ddLogError("flagSelection was not sent (malformed_selection). Loading the full flag configuration.")
        return invalid
    end if
    tags = flagsCanonicalizeList(selection.tags)
    keyPatterns = flagsCanonicalizeList(selection.keyPatterns)
    if (tags = invalid or keyPatterns = invalid)
        ddLogError("flagSelection was not sent (malformed_selection). Loading the full flag configuration.")
        return invalid
    end if
    if (tags.count() > 31 or keyPatterns.count() > 31)
        ddLogError("flagSelection was not sent (too_many_values). Loading the full flag configuration.")
        return invalid
    end if
    for each pattern in keyPatterns
        if (flagsUtf8Length(pattern) > 200)
            ddLogError("flagSelection was not sent (invalid_key_pattern). Loading the full flag configuration.")
            return invalid
        end if
    end for
    for each tag in tags
        if (flagsUtf8Length(tag) > 200)
            ddLogError("flagSelection was not sent (invalid_tag). Loading the full flag configuration.")
            return invalid
        end if
    end for
    if (tags.count() = 0 and keyPatterns.count() = 0)
        return invalid
    end if
    return {
        tags: tags
        keyPatterns: keyPatterns
    }
end function

' ----------------------------------------------------------------
' @param values (dynamic) an array of strings, or invalid
' @return (dynamic) the trimmed, unique and sorted values, or invalid when the input is malformed
' ----------------------------------------------------------------
function flagsCanonicalizeList(values as dynamic) as dynamic
    if (values = invalid)
        return []
    end if
    if (GetInterface(values, "ifArray") = invalid)
        return invalid
    end if
    unique = {}
    unique.SetModeCaseSensitive()
    for each value in values
        if (GetInterface(value, "ifString") = invalid)
            return invalid
        end if
        trimmed = value.Trim()
        if (trimmed <> "")
            unique[trimmed] = true
        end if
    end for
    result = flagsAaKeys(unique)
    result.Sort()
    return result
end function

' ----------------------------------------------------------------
' @param left (dynamic) a canonical flag selection, or invalid
' @param right (dynamic) a canonical flag selection, or invalid
' @return (boolean) true if both selections are the same
' ----------------------------------------------------------------
function flagsSelectionsEqual(left as dynamic, right as dynamic) as boolean
    if (left = invalid or right = invalid)
        return (left = invalid and right = invalid)
    end if
    return FormatJson(left.tags) = FormatJson(right.tags) and FormatJson(left.keyPatterns) = FormatJson(right.keyPatterns)
end function

' ----------------------------------------------------------------
' @param value (string) a string
' @return (integer) the number of UTF-8 bytes in the string
' ----------------------------------------------------------------
function flagsUtf8Length(value as string) as integer
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(value)
    return bytes.count()
end function

' ----------------------------------------------------------------
' @param value (dynamic) a value given by the customer
' @param fallback (string) the default value
' @return (string) the value if it is a string, else the default value
' ----------------------------------------------------------------
function flagsStringOrDefault(value as dynamic, fallback as string) as string
    if (GetInterface(value, "ifString") <> invalid)
        return value
    end if
    return fallback
end function

' ----------------------------------------------------------------
' @param value (dynamic) a value given by the customer
' @param fallback (boolean) the default value
' @return (boolean) the value if it is a boolean, else the default value
' ----------------------------------------------------------------
function flagsBooleanOrDefault(value as dynamic, fallback as boolean) as boolean
    if (GetInterface(value, "ifBoolean") <> invalid)
        return value
    end if
    return fallback
end function

' ----------------------------------------------------------------
' @param value (dynamic) a value given by the customer
' @param fallback (double) the default value
' @return (double) the value if it is a finite number, else the default value
' ----------------------------------------------------------------
function flagsNumberOrDefault(value as dynamic, fallback as double) as double
    if (flagsIsNumber(value))
        number# = value
        if (flagsIsFinite(number#))
            return number#
        end if
    end if
    return fallback
end function

' ----------------------------------------------------------------
' @param value (dynamic) a duration in seconds, or invalid
' @return (dynamic) the duration in seconds (negative values become 0), or invalid for no limit
' ----------------------------------------------------------------
function flagsOptionalDuration(value as dynamic) as dynamic
    if (not flagsIsNumber(value))
        return invalid
    end if
    seconds# = value
    if (not flagsIsFinite(seconds#) or seconds# < 0)
        return 0
    end if
    return seconds#
end function

' ----------------------------------------------------------------
' @param seconds (dynamic) a duration in seconds, or invalid
' @return (dynamic) the duration in milliseconds (longinteger), or invalid
' ----------------------------------------------------------------
function flagsSecondsToMillis(seconds as dynamic) as dynamic
    if (seconds = invalid)
        return invalid
    end if
    millis& = seconds * 1000
    return millis&
end function

' ----------------------------------------------------------------
' @param value (dynamic) any value
' @return (boolean) true if the value is an integer, longinteger, float or double
' ----------------------------------------------------------------
function flagsIsNumber(value as dynamic) as boolean
    ' Interfaces cover both boxed ("roInteger") and unboxed ("Integer") values
    return flagsIsWholeNumberType(value) or GetInterface(value, "ifFloat") <> invalid or GetInterface(value, "ifDouble") <> invalid
end function

' ----------------------------------------------------------------
' @param value (dynamic) any value
' @return (boolean) true if the value is an integer or a longinteger
' ----------------------------------------------------------------
function flagsIsWholeNumberType(value as dynamic) as boolean
    return GetInterface(value, "ifInt") <> invalid or GetInterface(value, "ifLongInt") <> invalid
end function

' ----------------------------------------------------------------
' @param value (double) a number
' @return (boolean) true if the number is neither NaN nor infinite
' ----------------------------------------------------------------
function flagsIsFinite(value as double) as boolean
    ' NaN is not equal to itself; infinity minus infinity is NaN
    if (value <> value)
        return false
    end if
    difference# = value - value
    return difference# = 0
end function

' ----------------------------------------------------------------
' Lists the keys of an associative array whose keys come from customers or from the server.
' A key such as "keys" or "count" hides the method of the same name, so no method is called.
' @param aa (object) an associative array
' @return (object) the array of keys
' ----------------------------------------------------------------
function flagsAaKeys(aa as object) as object
    keys = []
    for each key in aa
        keys.push(key)
    end for
    return keys
end function

' ----------------------------------------------------------------
' Counts the keys of an associative array whose keys come from customers or from the server.
' @param aa (object) an associative array
' @return (integer) the number of keys
' ----------------------------------------------------------------
function flagsAaCount(aa as object) as integer
    count = 0
    for each key in aa
        count = count + 1
    end for
    return count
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