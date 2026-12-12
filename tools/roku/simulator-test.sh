#!/usr/bin/env bash
# Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
# This product includes software developed at Datadog (https://www.datadoghq.com/).
# Copyright 2022-Today Datadog, Inc.

# Runs the test channel in the BrightScript Simulation Engine (brs-node), without a Roku device.
# Usage: simulator-test.sh <test.zip>, after `npm ci --prefix tools/simulator`
# SUITES lists the suites the simulator can run; the others need a device (`npm test`).
# Set SIMULATOR_SUITES (names separated by |) to run other suites.

set -euo pipefail

SUITES=(
    Datadog
    InternalLogger
    TimeUtils
    FlagsConfiguration
    FlagsPrecompute
    FlagsEvaluation
    FlagsExposures
    FlagsEvaluationTelemetry
    FlagsStore
    FlagsProvider
    FlagsFixtures
)
if [[ -n "${SIMULATOR_SUITES:-}" ]]; then
    IFS='|' read -ra SUITES <<< "$SIMULATOR_SUITES"
fi

ZIP="${1:?Usage: $0 <test.zip>}"
BRS_CLI="$(dirname "$0")/../simulator/node_modules/.bin/brs-cli"
TIMEOUT="${SIMULATOR_TIMEOUT:-600}"
LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT

joined="$(IFS='|'; echo "${SUITES[*]}")"
echo "---- Running suites in the simulator: ${joined}"

# The channel does not exit by itself: stop the simulator when the summary line is printed
"$BRS_CLI" --colors 0 --deep-link "suites=${joined},headless=true" "$ZIP" > "$LOG" 2>&1 &
pid=$!
tail -n +1 -f "$LOG" --pid "$pid" &
elapsed=0
summary=""
while kill -0 "$pid" 2> /dev/null && (( elapsed < TIMEOUT )); do
    summary="$(grep -E '^TEST RUN (COMPLETE|CRASHED|INCOMPLETE)' "$LOG" | tail -n 1 || true)"
    [[ -n "$summary" ]] && break
    sleep 2
    elapsed=$(( elapsed + 2 ))
done
kill "$pid" 2> /dev/null || true
wait "$pid" 2> /dev/null || true
summary="$(grep -E '^TEST RUN (COMPLETE|CRASHED|INCOMPLETE)' "$LOG" | tail -n 1 || true)"

echo "----"
if [[ -z "$summary" ]]; then
    echo "The test run did not finish: the simulator crashed or ran for more than ${TIMEOUT}s."
    exit 1
fi
grep -E '^\*\*\*   .* - (Fail|Crashed)' "$LOG" || true
echo "$summary"
[[ "$summary" =~ ^TEST\ RUN\ COMPLETE:.*\ failed=0\ crashed=0\  ]]
