#!/usr/bin/env bash
# Apply the last `mod run` results in a Moderne workspace to each repo's working tree.
# Used instead of `mod git apply`, which aborts on the binary maven-wrapper.jar change.
# Usage: apply_last_run.sh WORKSPACE_DIR
set -euo pipefail
ws="$(cd "${1:?workspace dir}" && pwd)"
run_id="$(ls -t "$ws/.moderne/run" | head -1)"
echo "Applying recipe run $run_id"
status=0; applied=0
while IFS= read -r patch; do
  repo="$(dirname "$(dirname "$(dirname "$(dirname "$patch")")")")"
  if git -C "$repo" apply --exclude=.mvn/wrapper/maven-wrapper.jar "$patch"; then
    echo "  applied: $(basename "$repo") ($(git -C "$repo" diff --shortstat))"; applied=$((applied + 1))
  else
    echo "  FAILED:  $(basename "$repo")"; status=1
  fi
done < <(find "$ws" -path "*/.moderne/run/$run_id/fix.patch" -not -path "$ws/.moderne/*")
if [ $applied -eq 0 ] && [ -z "${ALLOW_NO_CHANGES:-}" ]; then
  echo "No changes from recipe run $run_id (no fix.patch found). Failing so this can't pass silently."; exit 3
fi
exit $status
