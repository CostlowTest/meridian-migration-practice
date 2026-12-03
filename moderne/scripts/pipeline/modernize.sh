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
#   WORK           work dir, outside any git repo (default /meridian; add it to the stage sharedPaths), OUT (default $WORK/out)
#   TOOLS          dir with recipes/ and scripts/ (default: the repo this script lives in)
set -euo pipefail
cmd="${1:?subcommand}"
here="$(cd "$(dirname "$0")" && pwd)"
TOOLS="${TOOLS:-$(cd "$here/../.." && pwd)}"
WORK="${WORK:-/meridian}"; OUT="${OUT:-$WORK/out}"; WS="$WORK/ws"
REPOS="${REPOS:-common kyc-service}"
OWNER=CostlowTest
mkdir -p "$WORK" "$OUT" "$WS"
# mod treats an enclosing git repo as a repository to build. In Harness the codebase is cloned
# into /harness, so WORK must be outside it (e.g. /meridian, listed in the stage's sharedPaths).
if outer=$(cd "$WORK" && git rev-parse --show-toplevel 2>/dev/null); then
  echo "WORK=$WORK is inside the git repo $outer; set WORK outside it (e.g. /meridian + sharedPaths)"; exit 1
fi
t0=$(date +%s); trap 'echo "[$cmd] $(( $(date +%s) - t0 )) s"' EXIT

# Each Harness Run step may start with a fresh home, so every step ensures Maven can
# authenticate to GitHub Packages (server id github). Never overwrites an existing file.
ensure_maven_settings() {
  [ -n "${GITHUB_TOKEN:-}" ] || { echo "GITHUB_TOKEN is not set in this step"; exit 1; }
  mkdir -p ~/.m2
  if [ -e ~/.m2/settings.xml ]; then echo "using existing ~/.m2/settings.xml"; return; fi
  printf '%s\n' '<settings><servers><server><id>github</id>' \
    "<username>${GITHUB_ACTOR:-erikcostlow}</username>" \
    '<password>${env.GITHUB_TOKEN}</password></server></servers></settings>' > ~/.m2/settings.xml
  echo "wrote ~/.m2/settings.xml (server github)"
}
ensure_maven_settings
# The official maven Docker image sets MAVEN_CONFIG=/root/.m2. The repos' mvnw passes
# $MAVEN_CONFIG to Maven as command-line arguments, so Maven sees "/root/.m2" as a phase.
unset MAVEN_CONFIG MAVEN_ARGS

build_or_explain() {  # $1 = log name
  mod build "$WS" > "$OUT/$1" 2>&1 || true
  if grep -q "Failed to build" "$OUT/$1"; then
    echo "LST build failed:"
    grep -B3 "Failed to build" "$OUT/$1" | grep "▶" || true
    for f in $(grep -oE 'file://[^ ]*build\.log' "$OUT/$1" | sed 's#file://##' | sort -u); do
      echo "--- $f"; grep -E 'ERROR|Exception|rror:' "$f" | head -8; tail -15 "$f"
    done
    echo "--- $OUT/$1 (tail)"; tail -30 "$OUT/$1"
    exit 1
  fi
}

run_recipe() {  # $1 = recipe, $2 = log name; fails loudly with the log tail
  if ! mod run "$WS" --recipe "$1" > "$OUT/$2" 2>&1; then
    echo "mod run $1 FAILED:"; grep -E "✗|went wrong|Unable|rror" "$OUT/$2" | head -10; tail -25 "$OUT/$2"; exit 1
  fi
  echo "mod run $1: ok"
}

scan() {  # $1 = output csv
  build_or_explain "$cmd-build.log"
  run_recipe org.openrewrite.java.dependencies.DependencyVulnerabilityCheck "$cmd-scan.log"
  mod study "$WS" --last-recipe-run --data-table VulnerabilityReport > "$OUT/$cmd-study.log" 2>&1
  # The printed path format varies by terminal; take the newest data table file instead.
  csv=$(ls -t "$WS"/.moderne/run/*/datatables/*VulnerabilityReport.csv 2>/dev/null | head -1)
  [ -n "$csv" ] || { echo "no VulnerabilityReport produced"; exit 1; }
  cp "$csv" "$1"; echo "scan -> $1 ($(grep -vc '^#' "$1") rows)"
}

case "$cmd" in
setup)
  command -v mod >/dev/null || { echo "mod CLI missing in image"; exit 1; }
  [ -n "${MODERNE_TOKEN:-}" ] && mod config moderne edit --token "$MODERNE_TOKEN" https://app.moderne.io >/dev/null
  if [ -z "${SKIP_RECIPE_INSTALL:-}" ]; then
  mod config recipes jar install org.openrewrite.recipe:rewrite-migrate-java:LATEST \
    org.openrewrite.recipe:rewrite-spring:LATEST org.openrewrite.recipe:rewrite-java-dependencies:LATEST \
    org.openrewrite.recipe:rewrite-java-security:LATEST org.openrewrite.recipe:rewrite-testing-frameworks:LATEST \
    org.openrewrite:rewrite-maven:LATEST org.openrewrite:rewrite-xml:LATEST org.openrewrite:rewrite-java:LATEST \
    > "$OUT/setup-recipes.log" 2>&1 || { echo "recipe jar install failed"; tail -20 "$OUT/setup-recipes.log"; exit 1; }
  fi
  mod config recipes yaml install "$TOOLS/recipes/meridian-modernize.yml" >> "$OUT/setup-recipes.log" 2>&1
  { echo "cloneUrl,branch"; for r in $REPOS; do echo "https://github.com/$OWNER/meridian-$r.git,main"; done; } > "$WORK/repos.csv"
  for r in $REPOS; do git clone -q "https://x-access-token:${GITHUB_TOKEN}@github.com/$OWNER/meridian-$r.git" "$WS/$OWNER/meridian-$r"; done
  echo "cloned: $REPOS"
  ;;
before) scan "$OUT/before.csv" ;;
modernize)
  BRANCH="${BRANCH:-modernize/java17-$(date -u +%Y%m%d%H%M%S)}"
  build_or_explain modernize-build1.log
  run_recipe com.meridian.Java17Baseline modernize-run1.log
  "$TOOLS/scripts/apply_last_run.sh" "$WS"
  build_or_explain modernize-build2.log
  run_recipe com.meridian.PatchVulnerabilities modernize-run2.log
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
