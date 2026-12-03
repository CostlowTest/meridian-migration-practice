#!/usr/bin/env bash
# Emulate a release of one repo into the local Maven cache (~/.m2) at a given version,
# then put the working tree's pom versions back. For local wave testing only.
# Usage: local_release.sh REPO_DIR VERSION
set -euo pipefail
repo="$(cd "${1:?repo dir}" && pwd)"; version="${2:?version}"
log="/tmp/local-release-$(basename "$repo").log"
cd "$repo"
mvn -q -B versions:set -DnewVersion="$version" -DgenerateBackupPoms=true > "$log" 2>&1
status=0
mvn -q -B install -DskipTests >> "$log" 2>&1 || status=$?
mvn -q -B versions:revert >> "$log" 2>&1
echo "release $(basename "$repo") $version exit=$status (log $log)"
exit $status
