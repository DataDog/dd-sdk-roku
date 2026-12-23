' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/flags/flagsConfiguration.bs"
'*****************************************************************
'* Feature Flags: evaluation of a flag against a snapshot of assignments.
'* Pure functions only, so they can be tested without a device.
'*****************************************************************

' ----------------------------------------------------------------
' Evaluates a flag.
' @param snapshot (dynamic) the readable snapshot ({flags, context, requestDate, cached, errorCode}), or invalid
' @param flagKey (string) the flag key
' @param requestedType (string) the requested value type (see FlagValueType)
' @param defaultValue (dynamic) the value to return on error
' @param nowMs (longinteger) the current time in milliseconds since epoch
' @param staleAfterMs (dynamic) the soft age limit of assignments in milliseconds, or invalid
' @param expireAfterMs (dynamic) the hard age limit of assignments in milliseconds, or invalid
' @return (object) the details: {flagKey, value, variant, reason, errorCode, errorMessage, flagMetadata, assignment}
' ----------------------------------------------------------------
function flagsEvaluate(snapshot as dynamic, flagKey as string, requestedType as string, defaultValue as dynamic, nowMs as longinteger, staleAfterMs as dynamic, expireAfterMs as dynamic) as object
    if (snapshot = invalid)
        return flagsErrorDetails(flagKey, defaultValue, "PROVIDER_NOT_READY", "The flags client has no assignments yet.")
    end if
    if (snapshot.errorCode <> invalid)
        return flagsErrorDetails(flagKey, defaultValue, snapshot.errorCode, "The flags client is in error.")
    end if
    ageMs& = flagsSnapshotAge(snapshot, nowMs)
    if (expireAfterMs <> invalid and ageMs& >= expireAfterMs)
        return flagsErrorDetails(flagKey, defaultValue, "GENERAL", "The flag assignments expired.")
    end if
    assignment = snapshot.flags[flagKey]
    if (assignment = invalid)
        return flagsErrorDetails(flagKey, defaultValue, "FLAG_NOT_FOUND", "Flag " + flagKey + " was not found.")
    end if
    if (assignment.parseError)
        return flagsErrorDetails(flagKey, defaultValue, "PARSE_ERROR", "Flag " + flagKey + " has an unsupported value.")
    end if
    conversion = flagsConvertValue(assignment.variationValue, assignment.variationType, requestedType)
    if (not conversion.ok)
        return flagsErrorDetails(flagKey, defaultValue, "TYPE_MISMATCH", "Flag " + flagKey + " is not of type " + requestedType + ".")
    end if
    reason = assignment.reason
    if (staleAfterMs <> invalid and ageMs& >= staleAfterMs)
        reason = "STALE"
    else if (snapshot.cached = true)
        reason = "CACHED"
    end if
    metadata = {
        allocationKey: assignment.allocationKey
        doLog: assignment.doLog
        variationType: assignment.variationType
    }
    if (assignment.serialId <> invalid)
        metadata["__dd_split_serial_id"] = assignment.serialId
    end if
    prefixes = {
        HOOK: "__dd_feature."
        EXPOSURE: "__dd_exposure_feature."
        EVALUATION: "__dd_evaluation_feature."
    }
    for each feature in assignment.features
        for each destination in feature.destinations
            prefix = prefixes[destination]
            if (prefix <> invalid)
                metadata[prefix + feature.key] = feature.value
            end if
        end for
    end for
    return {
        flagKey: flagKey
        value: conversion.value
        variant: assignment.variationKey
        reason: reason
        errorCode: invalid
        errorMessage: invalid
        flagMetadata: metadata
        assignment: assignment
    }
end function

' ----------------------------------------------------------------
' @param flagKey (string) the flag key
' @param defaultValue (dynamic) the default value
' @param errorCode (string) the error code (see FlagsErrorCode)
' @param errorMessage (string) a human readable message
' @return (object) the details of a failed evaluation
' ----------------------------------------------------------------
function flagsErrorDetails(flagKey as string, defaultValue as dynamic, errorCode as string, errorMessage as string) as object
    return {
        flagKey: flagKey
        value: defaultValue
        variant: invalid
        reason: "ERROR"
        errorCode: errorCode
        errorMessage: errorMessage
        flagMetadata: {}
        assignment: invalid
    }
end function

' ----------------------------------------------------------------
' @param snapshot (object) a snapshot of assignments
' @param nowMs (longinteger) the current time in milliseconds since epoch
' @return (longinteger) the age of the assignments in milliseconds (a future request date counts as 0)
' ----------------------------------------------------------------
function flagsSnapshotAge(snapshot as object, nowMs as longinteger) as longinteger
    requestDate& = 0
    if (flagsIsNumber(snapshot.requestDate))
        requestDate& = snapshot.requestDate
    end if
    age& = nowMs - requestDate&
    if (age& < 0)
        age& = 0
    end if
    return age&
end function

' ----------------------------------------------------------------
' Converts a variation value to the requested type.
' Numbers convert between integer and double only when the conversion is exact.
' @param value (dynamic) the variation value
' @param variationType (string) the variation type from the response
' @param requestedType (string) the requested value type (see FlagValueType)
' @return (object) {ok, value}
' ----------------------------------------------------------------
function flagsConvertValue(value as dynamic, variationType as string, requestedType as string) as object
    mismatch = {
        ok: false
        value: invalid
    }
    if (requestedType = "boolean")
        if (variationType = "boolean")
            return {
                ok: true
                value: value
            }
        end if
    else if (requestedType = "string")
        if (variationType = "string")
            return {
                ok: true
                value: value
            }
        end if
    else if (requestedType = "object")
        if (variationType = "object")
            return {
                ok: true
                value: value
            }
        end if
    else if (requestedType = "integer")
        if (flagsIsNumber(value))
            return flagsToExactInteger(value)
        end if
    else if (requestedType = "float")
        if (flagsIsNumber(value))
            return flagsToExactDouble(value)
        end if
    end if
    return mismatch
end function

' ----------------------------------------------------------------
' @param value (dynamic) a number
' @return (object) {ok, value}: an integer when the value fits in 32 bits, else a longinteger
' ----------------------------------------------------------------
function flagsToExactInteger(value as dynamic) as object
    if (flagsIsWholeNumberType(value))
        whole& = value
    else
        number# = value
        ' 2^63 is the first double out of the longinteger range
        if (not flagsIsFinite(number#) or number# >= 9223372036854775807# or number# < -9223372036854775808#)
            return {
                ok: false
                value: invalid
            }
        end if
        whole& = number#
        check# = whole&
        if (check# <> number#)
            return {
                ok: false
                value: invalid
            }
        end if
    end if
    if (whole& >= -2147483648& and whole& <= 2147483647&)
        small% = whole&
        return {
            ok: true
            value: small%
        }
    end if
    return {
        ok: true
        value: whole&
    }
end function

' ----------------------------------------------------------------
' @param value (dynamic) a number
' @return (object) {ok, value}: a double that represents the value exactly
' ----------------------------------------------------------------
function flagsToExactDouble(value as dynamic) as object
    if (flagsIsWholeNumberType(value))
        whole& = value
        number# = whole&
        ' A whole value succeeds only if the double represents it exactly
        if (number# >= 9223372036854775807#)
            return {
                ok: false
                value: invalid
            }
        end if
        check& = number#
        if (check& <> whole&)
            return {
                ok: false
                value: invalid
            }
        end if
        return {
            ok: true
            value: number#
        }
    end if
    number# = value
    if (not flagsIsFinite(number#))
        return {
            ok: false
            value: invalid
        }
    end if
    return {
        ok: true
        value: number#
    }
end function