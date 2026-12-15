#!/bin/bash
set -e
# Unless explicitly stated otherwise all files in this repository are licensed under the Apache License Version 2.0.
# This product includes software developed at Datadog (https://www.datadoghq.com/).
# Copyright 2022-Today Datadog, Inc.

# usage: release.sh version

if [ -z "$1" ]; then
    echo "Error: version argument is required (e.g., release.sh 1.4.0)"
    exit 1
fi

cwd=`pwd`

rootdir=`git rev-parse --show-toplevel`
subdirs=("library" "test" "test-rooibos" "sample")

# Upgrade the version in the hardcoded value in the lib
hardcoded="library/source/datadogSdk.bs"
echo "---- Bump version in $hardcoded"
cd $rootdir
sed -i '' -E 's/    return "[0-9]*\.[0-9]*\.[0-9]*[a-z0-9-]*"/    return "'"$1"'"/g' $hardcoded

# Upgrade version defined in the package.json files
for subdir in "${subdirs[@]}";
do
    echo "---- Bump version in $subdir/package.json"
    cd $rootdir
    cd "$subdir"

    npm --no-git-tag-version version $1
done

echo "---- Bump version in root dir"
cd $rootdir
npm --no-git-tag-version version $1

echo "---- Removing old release zip archives"
OLD_ZIPS=$(git ls-files "datadogroku-*.zip" | grep -v "datadogroku-$1.zip" || true)
[ -n "$OLD_ZIPS" ] && git rm $OLD_ZIPS || true

echo "---- Creating a commit for version $1"
git add **/*.brs **/*.bs **/package.json package.json package-lock.json CHANGELOG.md
git add datadogroku-*.zip
git commit -s -m "Bump version to $1"

echo "---- Bumped all versions to $1"
cd $cwd

