#!/usr/bin/env bash
# Decides whether a commit has to be deployed: not if only documentation changed since the last DEPLOYED commit
# (comparing with the parent instead would hide code whose own deploy failed or never ran).
# Usage: script/deploy_needed.sh <sha>, in a full clone, with GITHUB_REPOSITORY and GH_TOKEN set.
#
# Prints `deploy=true` or `deploy=false` (for GITHUB_OUTPUT), then `base=<last deployed sha>` when it is known, and
# explains itself on stderr. When in doubt, deploys.
set -euo pipefail

HEAD_SHA="${1:?usage: deploy_needed.sh SHA}"

base=""
decide() {
  echo "$2" >&2
  echo "deploy=$1"
  if [ -n "$base" ]; then echo "base=$base"; fi
  exit 0
}

# The commit of the newest successful production deployment. It is read from the environment URL that deploy.yml sets
# and not from the deployment's own `sha`, which for a workflow_run is the tip of main at the time: possibly newer
# than what was deployed.
last_deployed_sha() {
  local ids id url
  local success_url='map(select(.state == "success")) | first | select(. != null) | "url:" + (.environment_url // "")'
  ids="$(gh api "repos/$GITHUB_REPOSITORY/deployments?environment=production&per_page=30" --jq '.[].id')" || return 1
  for id in $ids; do
    url="$(gh api "repos/$GITHUB_REPOSITORY/deployments/$id/statuses?per_page=100" --jq "$success_url")" || return 1
    [ -n "$url" ] || continue # never succeeded: look further back
    [[ "$url" =~ /commit/([0-9a-f]{40})$ ]] || return 1
    echo "${BASH_REMATCH[1]}"
    return 0
  done
  return 1
}

base="$(last_deployed_sha)" || decide true "Deploying: could not tell which commit was deployed last."
# --no-renames: moving a file from the code to the docs must list both paths.
changed="$(git -c core.quotePath=false diff --name-only --no-renames "$base" "$HEAD_SHA" --)" \
  || decide true "Deploying: could not compare with the last deployed commit ($base)."
[ -n "$changed" ] || decide false "Skipping the deploy: nothing changed since the last deployed commit ($base)."

while IFS= read -r path; do
  case "$path" in
    docs/* | .github/ISSUE_TEMPLATE/* | LICENSE) ;;
    */*) decide true "Deploying: $path changed since the last deployed commit ($base)." ;;
    *.md) ;;
    *) decide true "Deploying: $path changed since the last deployed commit ($base)." ;;
  esac
done <<< "$changed"

decide false "Skipping the deploy: only documentation changed since the last deployed commit ($base):
$changed"
