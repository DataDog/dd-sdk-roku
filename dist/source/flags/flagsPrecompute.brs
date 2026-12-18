' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/internalLogger.bs"
'import "pkg:/source/flags/flagsConfiguration.bs"
'*****************************************************************
'* Feature Flags: evaluation context, precompute request and response.
'* Pure functions only, so they can be tested without a device.
'*****************************************************************

' ----------------------------------------------------------------
' Validates an evaluation context and extracts the assignment token.
' The reserved `dd_assignment_token` attribute is removed from the attributes;
' only a usable token (printable ASCII without whitespace) is kept, to be sent as a header.
' Attributes that are not a string, a number or a boolean are dropped.
' @param context (dynamic) an associative array with `targetingKey` (string) and `attributes` (assocarray)
' @return (dynamic) {targetingKey, attributes, assignmentToken}, or invalid for an invalid context
' ----------------------------------------------------------------
function flagsNormalizeContext(context as dynamic) as dynamic
    if (GetInterface(context, "ifAssociativeArray") = invalid)
        return invalid
    end if
    targetingKey = context.targetingKey
    if (GetInterface(targetingKey, "ifString") = invalid)
        return invalid
    end if
    rawAttributes = context.attributes
    if (rawAttributes <> invalid and GetInterface(rawAttributes, "ifAssociativeArray") = invalid)
        return invalid
    end if
    attributes = {}
    attributes.SetModeCaseSensitive()
    assignmentToken = invalid
    if (rawAttributes <> invalid)
        for each name in rawAttributes
            value = rawAttributes[name]
            if (name = "dd_assignment_token")
                assignmentToken = flagsUsableAssignmentToken(value)
            else if (GetInterface(value, "ifString") <> invalid or GetInterface(value, "ifBoolean") <> invalid or flagsIsNumber(value))
                attributes[name] = value
            else if (value <> invalid)
                ddLogWarning("Ignoring the evaluation context attribute " + name + ": only strings, numbers and booleans are supported.")
            end if
        end for
    end if
    return {
        targetingKey: targetingKey
        attributes: attributes
        assignmentToken: assignmentToken
    }
end function

' ----------------------------------------------------------------
' @param value (dynamic) the value of the `dd_assignment_token` attribute
' @return (dynamic) the token if it is usable, else invalid
' ----------------------------------------------------------------
function flagsUsableAssignmentToken(value as dynamic) as dynamic
    if (value = invalid)
        return invalid
    end if
    if (GetInterface(value, "ifString") = invalid or value = "")
        ddLogWarning("Ignoring an unusable dd_assignment_token attribute.")
        return invalid
    end if
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(value)
    for each byte in bytes
        if (byte < &h21 or byte > &h7E)
            ddLogWarning("Ignoring an unusable dd_assignment_token attribute.")
            return invalid
        end if
    end for
    return value
end function

' ----------------------------------------------------------------
' @param left (dynamic) a normalized evaluation context, or invalid
' @param right (dynamic) a normalized evaluation context, or invalid
' @return (boolean) true if both contexts have the same targeting key and attributes
' ----------------------------------------------------------------
function flagsContextsEqual(left as dynamic, right as dynamic) as boolean
    if (left = invalid or right = invalid)
        return false
    end if
    return left.targetingKey = right.targetingKey and flagsSortedJson(left.attributes) = flagsSortedJson(right.attributes)
end function

' ----------------------------------------------------------------
' Builds the body of a precompute assignments request.
' @param env (string) the environment
' @param context (object) a normalized evaluation context
' @param selection (dynamic) a canonical flag selection, or invalid
' @param libraryVersion (string) the SDK version
' @return (string) the JSON body
' ----------------------------------------------------------------
function flagsBuildRequestBody(env as string, context as object, selection as dynamic, libraryVersion as string) as string
    attributes = {
        env: {
            dd_env: env
        }
        source: {
            sdk_name: flagsSdkName()
            sdk_version: libraryVersion
        }
        subject: {
            targeting_key: context.targetingKey
            targeting_attributes: context.attributes
        }
    }
    if (selection <> invalid)
        attributes.flag_selection = {
            tags: selection.tags
            key_patterns: selection.keyPatterns
        }
    end if
    return FormatJson({
        data: {
            type: "precompute-assignments-request"
            attributes: attributes
        }
    })
end function

' ----------------------------------------------------------------
' Builds the headers of a precompute assignments request.
' Custom headers are only sent to a custom endpoint, so that proxy credentials never reach Datadog.
' @param configuration (object) the normalized flags configuration
' @param context (object) a normalized evaluation context
' @return (object) the headers
' ----------------------------------------------------------------
function flagsBuildRequestHeaders(configuration as object, context as object) as object
    headers = {}
    if (configuration.customFlagsEndpoint <> "")
        headers.append(configuration.customFlagsHeaders)
    end if
    headers["Content-Type"] = "application/vnd.api+json"
    headers["dd-client-token"] = configuration.clientToken
    if (configuration.applicationId <> "")
        headers["dd-application-id"] = configuration.applicationId
    end if
    if (configuration.service <> "")
        headers["dd-service"] = configuration.service
    end if
    if (context.assignmentToken <> invalid)
        headers["DD-Assignment-Token"] = context.assignmentToken
    end if
    return headers
end function

' ----------------------------------------------------------------
' Parses a precompute assignments response.
' A flag entry that is malformed is skipped, without failing its siblings.
' A flag entry with an unsupported variation type is kept, and evaluates with PARSE_ERROR.
' @param body (string) the response body
' @return (dynamic) {flags, observeFullEvaluationData}, or invalid if the response is not usable
' ----------------------------------------------------------------
function flagsParseResponse(body as string) as dynamic
    json = ParseJson(body)
    if (GetInterface(json, "ifAssociativeArray") = invalid)
        return invalid
    end if
    data = json.data
    if (GetInterface(data, "ifAssociativeArray") = invalid)
        return invalid
    end if
    attributes = data.attributes
    if (GetInterface(attributes, "ifAssociativeArray") = invalid)
        return invalid
    end if
    rawFlags = attributes.flags
    if (GetInterface(rawFlags, "ifAssociativeArray") = invalid)
        return invalid
    end if
    if (attributes.obfuscation <> invalid or attributes.obfuscated = true)
        ' Obfuscated flag keys are not supported in this version
        ddLogError("Ignoring a flags response with obfuscated flag keys.")
        return invalid
    end if
    return {
        flags: flagsParseAssignments(rawFlags)
        observeFullEvaluationData: (attributes.observeFullEvaluationData = true)
    }
end function

' ----------------------------------------------------------------
' @param rawFlags (object) the `flags` object of a response or of a stored snapshot
' @return (object) the valid assignments, keyed by flag key (case sensitive)
' ----------------------------------------------------------------
function flagsParseAssignments(rawFlags as object) as object
    flags = {}
    flags.SetModeCaseSensitive()
    for each flagKey in rawFlags
        assignment = flagsParseAssignment(rawFlags[flagKey])
        if (assignment <> invalid)
            flags[flagKey] = assignment
        else
            ddLogWarning("Ignoring the malformed assignment for flag " + flagKey)
        end if
    end for
    return flags
end function

' ----------------------------------------------------------------
' @param raw (dynamic) a single flag entry
' @return (dynamic) the assignment, or invalid if the entry is malformed
' ----------------------------------------------------------------
function flagsParseAssignment(raw as dynamic) as dynamic
    if (GetInterface(raw, "ifAssociativeArray") = invalid)
        return invalid
    end if
    variationType = raw.variationType
    if (GetInterface(variationType, "ifString") = invalid)
        return invalid
    end if
    assignment = {
        allocationKey: flagsStringOrDefault(raw.allocationKey, "")
        variationKey: flagsStringOrDefault(raw.variationKey, "")
        variationType: variationType
        variationValue: raw.variationValue
        reason: flagsStringOrDefault(raw.reason, "")
        doLog: (raw.doLog = true)
        serialId: invalid
        features: flagsParseFeatures(raw.features)
        parseError: false
    }
    if (flagsIsWholeNumberType(raw.serialId))
        assignment.serialId = raw.serialId
    end if
    if (not flagsIsValueOfVariationType(raw.variationValue, variationType))
        ' Unsupported types and values that don't match their type evaluate with PARSE_ERROR
        assignment.parseError = true
        assignment.variationValue = invalid
    end if
    return assignment
end function

' ----------------------------------------------------------------
' @param value (dynamic) a variation value
' @param variationType (string) the variation type from the response
' @return (boolean) true if the value matches the type
' ----------------------------------------------------------------
function flagsIsValueOfVariationType(value as dynamic, variationType as string) as boolean
    if (variationType = "boolean")
        return GetInterface(value, "ifBoolean") <> invalid
    else if (variationType = "string")
        return GetInterface(value, "ifString") <> invalid
    else if (variationType = "integer" or variationType = "float" or variationType = "number")
        return flagsIsNumber(value)
    else if (variationType = "object")
        return GetInterface(value, "ifAssociativeArray") <> invalid or GetInterface(value, "ifArray") <> invalid
    end if
    return false
end function

' ----------------------------------------------------------------
' Parses the split `features` of an assignment. Invalid entries are skipped;
' on a repeated key, the first valid entry wins.
' @param raw (dynamic) the `features` array
' @return (object) an array of {key, value, destinations}
' ----------------------------------------------------------------
function flagsParseFeatures(raw as dynamic) as object
    features = []
    if (GetInterface(raw, "ifArray") = invalid)
        return features
    end if
    seen = {}
    seen.SetModeCaseSensitive()
    for each entry in raw
        if (GetInterface(entry, "ifAssociativeArray") <> invalid)
            key = entry.key
            value = entry.value
            validValue = GetInterface(value, "ifString") <> invalid or GetInterface(value, "ifBoolean") <> invalid
            if (flagsIsNumber(value))
                number# = value
                validValue = flagsIsFinite(number#)
            end if
            destinations = []
            if (GetInterface(entry.destinations, "ifArray") <> invalid)
                for each destination in entry.destinations
                    if (GetInterface(destination, "ifString") <> invalid and destination <> "")
                        destinations.push(destination)
                    end if
                end for
            end if
            if (GetInterface(key, "ifString") <> invalid and key <> "" and validValue and destinations.count() > 0 and seen[key] = invalid)
                seen[key] = true
                features.push({
                    key: key
                    value: value
                    destinations: destinations
                })
            end if
        end if
    end for
    return features
end function

' ----------------------------------------------------------------
' @param features (object) the split features of an assignment
' @param destination (string) one of "HOOK", "EXPOSURE", "EVALUATION"
' @return (object) the features routed to the destination, keyed by feature key
' ----------------------------------------------------------------
function flagsFeaturesForDestination(features as object, destination as string) as object
    result = {}
    result.SetModeCaseSensitive()
    for each feature in features
        for each candidate in feature.destinations
            if (candidate = destination)
                result[feature.key] = feature.value
                exit for
            end if
        end for
    end for
    return result
end function

' ----------------------------------------------------------------
' @param status (integer) the HTTP status code
' @param body (string) the response body
' @return (boolean) true if the response rejects the assignment token
' ----------------------------------------------------------------
function flagsIsAuthorizationFailure(status as integer, body as string) as boolean
    if (status <> 401)
        return false
    end if
    json = ParseJson(body)
    if (GetInterface(json, "ifAssociativeArray") = invalid or GetInterface(json.errors, "ifArray") = invalid)
        return false
    end if
    for each error in json.errors
        if (GetInterface(error, "ifAssociativeArray") <> invalid and error.code = "ASSIGNMENT_AUTHORIZATION_FAILED")
            return true
        end if
    end for
    return false
end function

' ----------------------------------------------------------------
' Serializes a value to JSON with the keys of every associative array sorted,
' so that equal values always give the same string.
' @param value (dynamic) a JSON-compatible value
' @return (string) the JSON string
' ----------------------------------------------------------------
function flagsSortedJson(value as dynamic) as string
    if (GetInterface(value, "ifAssociativeArray") <> invalid)
        keys = flagsAaKeys(value)
        keys.Sort()
        parts = []
        for each key in keys
            parts.push(FormatJson(key) + ":" + flagsSortedJson(value[key]))
        end for
        return "{" + parts.Join(",") + "}"
    else if (GetInterface(value, "ifArray") <> invalid)
        parts = []
        for each item in value
            parts.push(flagsSortedJson(item))
        end for
        return "[" + parts.Join(",") + "]"
    else if (value = invalid)
        return "null"
    end if
    return FormatJson(value)
end function