#!/bin/bash
# Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
# This product includes software developed at Datadog (https://www.datadoghq.com/).
# Copyright 2022-Today Datadog, Inc.

# usage: rooibos-test.sh package.zip
#
# Runs a Rooibos test package headless in brs-node (no Roku device).
# brs-cli exits with 0 when the tests fail, so the result comes from the
# "[Rooibos Result]" line that Rooibos prints at the end of the run.
# Writes <package>.log and, when Rooibos prints one, <package>-junit.xml,
# and prints a summary of the results at the end.

set -uo pipefail

package="$1"
log="${package%.zip}.log"
junit="${package%.zip}-junit.xml"
sources="$(dirname "$(dirname "$package")")/source"
timeout_seconds="${ROOIBOS_TIMEOUT_SECONDS:-600}"

export BRS_NO_UPDATE_CHECK=1

# Runs a command and stops it after $1 seconds, with exit code 124 like GNU timeout.
# macOS does not have GNU timeout, so without it a watchdog stops the command.
run_with_timeout() {
    local seconds="$1"
    shift
    if command -v timeout > /dev/null; then
        timeout "$seconds" "$@"
        return
    fi
    local marker
    marker="$(mktemp)"
    rm -f "$marker"
    # With job control, the command gets its own process group, so the watchdog
    # can also stop the node process that npx starts.
    set -m
    "$@" &
    local pid=$!
    (sleep "$seconds"; touch "$marker"; kill -TERM -- "-$pid") > /dev/null 2>&1 &
    local watchdog=$!
    set +m
    # The command is not in the foreground process group, so Ctrl-C does not reach it.
    trap 'kill -TERM -- "-$pid" "-$watchdog" 2> /dev/null; exit 130' INT TERM
    wait "$pid"
    local code=$?
    kill -TERM -- "-$watchdog" 2> /dev/null
    wait "$watchdog" 2> /dev/null
    if [ -e "$marker" ]; then
        rm -f "$marker"
        return 124
    fi
    return $code
}

echo "---- Running $package in brs-node (version ‘$(npx --no-install brs-cli --version)’)"
# cspell:ignore SIGTTOU
# Redirect stdin from /dev/null: run_with_timeout puts brs-cli in a separate
# process group, so a TTY stdin causes brs-cli to trigger SIGTTOU when
# switching to raw mode and suspend indefinitely.
run_with_timeout "$timeout_seconds" npx --no-install brs-cli --colors 0 "$package" < /dev/null 2>&1 | tee "$log"
status=${PIPESTATUS[0]}

awk '/^<\?xml/ { found = 1 } found { print } found && /<\/testsuites>/ { exit }' "$log" > "$junit"
if [ ! -s "$junit" ]; then
    rm -f "$junit"
fi

print_summary() {
    echo "---- Rooibos summary"
    if [ -s "$junit" ]; then
        grep -o '<testsuite name="[^"]*" tests="[0-9]*" failures="[0-9]*" skipped="[0-9]*"' "$junit" |
            sed -E 's/<testsuite name="([^"]*)" tests="([0-9]*)" failures="([0-9]*)" skipped="([0-9]*)"/\1 \2 \3 \4/' |
            awk 'BEGIN { printf "%-40s %6s %6s %8s\n", "Suite", "Tests", "Failed", "Skipped" }
                 { printf "%-40s %6s %6s %8s\n", $1, $2, $3, $4 }'
    fi
    sed -n -E 's/^ *(Total|Passed|Crashed|Failed|Ignored|Time): (.*)$/\1: \2/p' "$log"
    if [ -s "$junit" ] && grep -qE '<(failure|error) ' "$junit"; then
        echo "Failed tests:"
        grep -oE '<testcase name="[^"]*"[^>]*classname="[^"]*"><(failure|error) message="[^"]*"' "$junit" |
            sed -E 's/<testcase name="([^"]*)".*file="[^"]*\/([^"\/]*)" classname="[^"]*"><(failure|error) message="([^"]*)"/  \2 \1: \4/' |
            sed -e 's/&quot;/"/g' -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g'
    fi
}

print_summary

if (( status == 124 )); then
    echo "✘ The tests did not finish in ${timeout_seconds}s"
    exit 1
elif (( status > 0 )); then
    echo "✘ brs-cli exited with code $status"
    exit $status
elif grep -rnE '^[[:space:]]*@only' "$sources"; then
    echo "✘ Remove @only: it skips the other tests"
    exit 1
elif ! grep -qE '^ *Total: [1-9]' "$log"; then
    echo "✘ No Rooibos test ran"
    exit 1
elif grep -q '^\[Rooibos Result\]: PASS' "$log"; then
    echo "✔ All Rooibos tests passed"
    exit 0
fi

echo "✘ Rooibos tests failed or did not finish"
exit 1
