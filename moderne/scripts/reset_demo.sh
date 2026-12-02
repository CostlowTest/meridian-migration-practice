#!/usr/bin/env bash
# Reset the live demo: close open PRs from modernize/* branches and delete those branches
# in every CostlowTest/meridian-* repo. Never touches main, path/* or ai/*.
# Dry run by default. Usage: reset_demo.sh [--apply]
# Auth: GITHUB_TOKEN, or `gh auth token`. Uses curl (gh can't get through the office proxy).
set -euo pipefail
apply=0; [ "${1:-}" = "--apply" ] && apply=1
owner=CostlowTest
repos=(common security rest-client product-service customer-service order-service inventory-service
       notification-service kyc-service risk-score-service fraud-detection-service)
token="${GITHUB_TOKEN:-$(gh auth token)}"
api() { curl -fsS -H "Authorization: token $token" -H "Accept: application/vnd.github+json" "$@"; }

[ $apply -eq 1 ] && echo "APPLY mode" || echo "DRY RUN (pass --apply to change anything)"
total=0
for r in "${repos[@]}"; do
  repo="meridian-$r"
  # Branch list via git (no API paging), filtered strictly to modernize/*
  branches=$(git ls-remote --heads "https://github.com/$owner/$repo.git" 'refs/heads/modernize/*' | awk '{print $2}' | sed 's#refs/heads/##')
  for b in $branches; do
    case "$b" in modernize/*) ;; *) echo "  refusing non-modernize branch $b"; continue ;; esac
    prs=$(api "https://api.github.com/repos/$owner/$repo/pulls?state=open&head=$owner:$b" | python3 -c 'import json,sys;print(" ".join(str(p["number"]) for p in json.load(sys.stdin)))')
    for n in $prs; do
      echo "  $repo: close PR #$n ($b)"
      [ $apply -eq 1 ] && api -X PATCH "https://api.github.com/repos/$owner/$repo/pulls/$n" -d '{"state":"closed"}' >/dev/null
    done
    echo "  $repo: delete branch $b"
    [ $apply -eq 1 ] && api -X DELETE "https://api.github.com/repos/$owner/$repo/git/refs/heads/$b" >/dev/null
    total=$((total + 1))
  done
done
echo "$total modernize/* branch(es) $([ $apply -eq 1 ] && echo deleted || echo 'would be deleted')"
