' Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
' This product includes software developed at Datadog (https://www.datadoghq.com/).
' Copyright 2022-Today Datadog, Inc.
'import "pkg:/source/flags/flagsConfiguration.bs"
'import "pkg:/source/flags/flagsPrecompute.bs"
'*****************************************************************
'* Feature Flags: exposure deduplication and exposure events.
'* Pure functions only, so they can be tested without a device.
'*****************************************************************

' ----------------------------------------------------------------
' Creates a least-recently-used cache.
' Each access appends the key to a queue; entries are evicted from the queue's head
' when the cache is over capacity, and stale queue entries are skipped.
' @param capacity (integer) the maximum number of entries
' @return (object) the cache
' ----------------------------------------------------------------
function flagsLruCreate(capacity as integer) as object
    entries = {}
    entries.SetModeCaseSensitive()
    return {
        capacity: capacity
        entries: entries
        queue: []
        queueHead: 0
        tick: 0
    }
end function

' ----------------------------------------------------------------
' @param cache (object) a cache created with flagsLruCreate
' @param key (string) the key
' @return (dynamic) the value stored for the key, or invalid. The key becomes the most recently used.
' ----------------------------------------------------------------
function flagsLruGet(cache as object, key as string) as dynamic
    entry = cache.entries[key]
    if (entry = invalid)
        return invalid
    end if
    flagsLruTouch(cache, key, entry)
    return entry.value
end function

' ----------------------------------------------------------------
' Stores a value, and evicts the least recently used entries over capacity.
' @param cache (object) a cache created with flagsLruCreate
' @param key (string) the key
' @param value (dynamic) the value
' ----------------------------------------------------------------
sub flagsLruPut(cache as object, key as string, value as dynamic)
    entry = cache.entries[key]
    if (entry = invalid)
        entry = {
            value: value
            tick: 0
        }
        cache.entries[key] = entry
    else
        entry.value = value
    end if
    flagsLruTouch(cache, key, entry)
    while (cache.entries.count() > cache.capacity and cache.queueHead < cache.queue.count())
        oldest = cache.queue[cache.queueHead]
        cache.queue[cache.queueHead] = invalid
        cache.queueHead = cache.queueHead + 1
        candidate = cache.entries[oldest.key]
        if (candidate <> invalid and candidate.tick = oldest.tick)
            cache.entries.Delete(oldest.key)
        end if
    end while
    flagsLruCompact(cache)
end sub

' ----------------------------------------------------------------
' @param cache (object) a cache created with flagsLruCreate
' @param key (string) the key
' @param entry (object) the entry of the key
' ----------------------------------------------------------------
sub flagsLruTouch(cache as object, key as string, entry as object)
    cache.tick = cache.tick + 1
    entry.tick = cache.tick
    cache.queue.push({
        key: key
        tick: cache.tick
    })
end sub

' ----------------------------------------------------------------
' Drops the stale queue entries when the queue grows too long.
' @param cache (object) a cache created with flagsLruCreate
' ----------------------------------------------------------------
sub flagsLruCompact(cache as object)
    if (cache.queue.count() - cache.queueHead <= (cache.capacity * 4) and cache.queueHead <= cache.capacity)
        return
    end if
    compacted = []
    for i = cache.queueHead to cache.queue.count() - 1
        item = cache.queue[i]
        if (item <> invalid)
            entry = cache.entries[item.key]
            if (entry <> invalid and entry.tick = item.tick)
                compacted.push(item)
            end if
        end if
    end for
    cache.queue = compacted
    cache.queueHead = 0
end sub

' ----------------------------------------------------------------
' Records an exposure in the deduplication cache.
' @param cache (object) a cache created with flagsLruCreate
' @param targetingKey (string) the targeting key of the subject
' @param flagKey (string) the flag key
' @param assignment (object) the assignment that was served
' @return (boolean) true if the exposure is new and must be logged
' ----------------------------------------------------------------
function flagsShouldLogExposure(cache as object, targetingKey as string, flagKey as string, assignment as object) as boolean
    if (not assignment.doLog)
        return false
    end if
    cacheKey = flagsSortedJson([
        targetingKey
        flagKey
    ])
    cacheValue = flagsSortedJson([
        assignment.allocationKey
        assignment.variationKey
        assignment.serialId
    ])
    if (flagsLruGet(cache, cacheKey) = cacheValue)
        return false
    end if
    flagsLruPut(cache, cacheKey, cacheValue)
    return true
end function

' ----------------------------------------------------------------
' @param flagKey (string) the flag key
' @param assignment (object) the assignment that was served
' @param context (object) the normalized evaluation context of the assignments
' @param timestamp (longinteger) the evaluation time in milliseconds since epoch
' @return (object) the exposure event
' ----------------------------------------------------------------
function flagsBuildExposureEvent(flagKey as string, assignment as object, context as object, timestamp as longinteger) as object
    event = {
        timestamp: timestamp
        allocation: {
            key: assignment.allocationKey
        }
        flag: {
            key: flagKey
        }
        variant: {
            key: assignment.variationKey
        }
        subject: {
            id: context.targetingKey
            attributes: context.attributes
        }
    }
    if (assignment.serialId <> invalid)
        event.serial_id = assignment.serialId
    end if
    features = flagsFeaturesForDestination(assignment.features, "EXPOSURE")
    if (flagsAaCount(features) > 0)
        event.features = features
    end if
    return event
end function