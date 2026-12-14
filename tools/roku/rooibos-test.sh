#!/bin/bash
# Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
# This product includes software developed at Datadog (https://www.datadoghq.com/).
# Copyright 2022-Today Datadog, Inc.

# usage: rooibos-test.sh package.zip
#
# Runs a Rooibos test package headless in brs-node (no Roku device).
# brs-cli exits with 0 when the tests fail, so the result comes from the
# "[Rooibos Result]" line that Rooibos prints at the end of the run.
# Writes <package>.log and, when Rooibos prints one, <package>-junit.xml.

set -uo pipefail

package="$1"
log="${package%.zip}.log"
junit="${package%.zip}-junit.xml"
timeout_seconds="${ROOIBOS_TIMEOUT_SECONDS:-600}"

export BRS_NO_UPDATE_CHECK=1

echo "---- Running $package in brs-node (version ‘$(npx --no-install brs-cli --version)’)"
timeout "$timeout_seconds" npx --no-install brs-cli --colors 0 "$package" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}

awk '/^<\?xml/ { found = 1 } found { print } found && /<\/testsuites>/ { exit }' "$log" > "$junit"
if [ ! -s "$junit" ]; then
    rm -f "$junit"
fi

if (( status == 124 )); then
    echo "✘ The tests did not finish in ${timeout_seconds}s"
    exit 1
elif (( status > 0 )); then
    echo "✘ brs-cli exited with code $status"
    exit $status
elif grep -q '^\[Rooibos Result\]: PASS' "$log"; then
    echo "✔ All Rooibos tests passed"
    exit 0
fi

echo "✘ Rooibos tests failed or did not finish"
exit 1
