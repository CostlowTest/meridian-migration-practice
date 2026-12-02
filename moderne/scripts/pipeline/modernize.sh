#!/usr/bin/env bash
# Meridian modernize pipeline, one subcommand per Harness stage/step.
#   setup     install mod CLI recipes, write Maven settings for GitHub Packages, clone repos
#   before    LST build + vulnerability scan on main          -> $OUT/before.csv
#   modernize Java 17 path (2 passes), commit, push $BRANCH
#   after     LST build + vulnerability scan on the new code  -> $OUT/after.csv
#   compare   before/after report                            -> $OUT/report/{report.html,summary.md,outputs.env}
#
# Env:
#   REPOS          space-separated repo suffixes, e.g. "common kyc-service" (default: common kyc-service)
#   BRANCH         branch to push (default modernize/java17-<UTC timestamp>)
#   GITHUB_TOKEN   token with repo + read:packages (push and Maven resolve)
#   GITHUB_ACTOR   GitHub user for Maven auth (default erikcostlow)
#   MODERNE_TOKEN  optional; if set, `mod config moderne edit --token` is run
#   WORK           work dir (default /harness/meridian), OUT (default $WORK/out)
#   TOOLS          dir with recipes/ and scripts/ (default: the repo this script lives in)
set -euo pipefail
cmd="${1:?subcommand}"
here="$(cd "$(dirname "$0")" && pwd)"
TOOLS="${TOOLS:-$(cd "$here/../.." && pwd)}"
WORK="${WORK:-/harness/meridian}"; OUT="${OUT:-$WORK/out}"; WS="$WORK/ws"
REPOS="${REPOS:-common kyc-service}"
OWNER=CostlowTest
mkdir -p "$WORK" "$OUT" "$WS"
t0=$(date +%s); trap 'echo "[$cmd] $(( $(date +%s) - t0 )) s"' EXIT

scan() {  # $1 = output csv
  mod build "$WS" > "$OUT/$cmd-build.log" 2>&1 || true
  if grep -q "Failed to build" "$OUT/$cmd-build.log"; then
    echo "LST build failed:"; grep -B3 "Failed to build" "$OUT/$cmd-build.log" | grep "▶"; exit 1
  fi
  mod run "$WS" --recipe org.openrewrite.java.dependencies.DependencyVulnerabilityCheck > "$OUT/$cmd-scan.log" 2>&1
  csv=$(mod study "$WS" --last-recipe-run --data-table VulnerabilityReport 2>&1 | grep -oE '/[^ ]*VulnerabilityReport\.csv' | head -1)
  [ -n "$csv" ] || { echo "no VulnerabilityReport produced"; exit 1; }
  cp "$csv" "$1"; echo "scan -> $1 ($(grep -vc '^#' "$1") rows)"
}

case "$cmd" in
setup)
  command -v mod >/dev/null || { echo "mod CLI missing in image"; exit 1; }
  [ -n "${MODERNE_TOKEN:-}" ] && mod config moderne edit --token "$MODERNE_TOKEN" https://app.moderne.io >/dev/null
  mkdir -p ~/.m2
  if [ -e ~/.m2/settings.xml ]; then echo "~/.m2/settings.xml exists, leaving it"; else
  cat > ~/.m2/settings.xml <<EOF
<settings><servers><server><id>github</id><username>${GITHUB_ACTOR:-erikcostlow}</username><password>\${env.GITHUB_TOKEN}</password></server></servers></settings>
EOF
  fi
  if [ -z "${SKIP_RECIPE_INSTALL:-}" ]; then
  mod config recipes jar install org.openrewrite.recipe:rewrite-migrate-java:LATEST \
    org.openrewrite.recipe:rewrite-spring:LATEST org.openrewrite.recipe:rewrite-java-dependencies:LATEST \
    org.openrewrite.recipe:rewrite-java-security:LATEST > "$OUT/setup-recipes.log" 2>&1
  fi
  mod config recipes yaml install "$TOOLS/recipes/meridian-modernize.yml" >> "$OUT/setup-recipes.log" 2>&1
  { echo "cloneUrl,branch"; for r in $REPOS; do echo "https://github.com/$OWNER/meridian-$r.git,main"; done; } > "$WORK/repos.csv"
  for r in $REPOS; do git clone -q "https://x-access-token:${GITHUB_TOKEN}@github.com/$OWNER/meridian-$r.git" "$WS/$OWNER/meridian-$r"; done
  echo "cloned: $REPOS"
  ;;
before) scan "$OUT/before.csv" ;;
modernize)
  BRANCH="${BRANCH:-modernize/java17-$(date -u +%Y%m%d%H%M%S)}"
  mod build "$WS" > "$OUT/modernize-build1.log" 2>&1
  mod run "$WS" --recipe com.meridian.Java17Baseline > "$OUT/modernize-run1.log" 2>&1
  "$TOOLS/scripts/apply_last_run.sh" "$WS"
  mod build "$WS" > "$OUT/modernize-build2.log" 2>&1
  mod run "$WS" --recipe com.meridian.PatchVulnerabilities > "$OUT/modernize-run2.log" 2>&1
  "$TOOLS/scripts/apply_last_run.sh" "$WS"
  for r in $REPOS; do
    d="$WS/$OWNER/meridian-$r"
    git -C "$d" -c user.name="Meridian Modernize Pipeline" -c user.email="noreply@harness.io" checkout -q -b "$BRANCH"
    git -C "$d" add -A
    git -C "$d" -c user.name="Meridian Modernize Pipeline" -c user.email="noreply@harness.io" \
      commit -q -m "Modernize: Java 17 + patched dependencies (com.meridian.Java17Baseline, com.meridian.PatchVulnerabilities)"
    git -C "$d" push -q origin "$BRANCH"
    echo "pushed $r -> https://github.com/$OWNER/meridian-$r/compare/main...$BRANCH"
  done
  echo "BRANCH=$BRANCH" > "$OUT/branch.env"
  ;;
after) scan "$OUT/after.csv" ;;
compare)
  ls "$WS/$OWNER" | sed "s#^#$OWNER/#" > "$OUT/repos.txt"
  python3 -I "$TOOLS/scripts/vuln_compare.py" "$OUT/before.csv" "$OUT/after.csv" "$OUT/report" \
    --scanned-after "$OUT/repos.txt" --title "Meridian Payments: Java 17 + patched dependencies"
  ;;
*) echo "unknown subcommand $cmd"; exit 2 ;;
esac
