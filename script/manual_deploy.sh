#!/usr/bin/env bash
# Decides what a manually started deploy (workflow_dispatch) ships. Always deploys, but not always by building:
# the point is usually only to apply changed secrets and variables.
# Usage: script/manual_deploy.sh <head sha of main> <rebuild: true|false>, in a full clone, logged in to the registry,
# with GITHUB_REPOSITORY and GH_TOKEN set.
#
# Prints `deploy=true`, `sha=` (the commit to deploy) and `build=` (for GITHUB_OUTPUT), and explains itself on stderr.
set -euo pipefail

HEAD_SHA="${1:?usage: manual_deploy.sh SHA REBUILD}"
REBUILD="${2:?usage: manual_deploy.sh SHA REBUILD}"
REPOSITORY="${GITHUB_REPOSITORY:?}"

decide() { # sha, build, reason
  echo "$3" >&2
  printf 'deploy=true\nsha=%s\nbuild=%s\n' "$1" "$2"
  exit 0
}
refuse() { echo "::error::$1" >&2; exit 1; }
image_exists() { docker buildx imagetools inspect "ghcr.io/${REPOSITORY,,}:$1" > /dev/null 2>&1; }

if [ "$REBUILD" = "true" ]; then
  # An automatic deploy only ever builds what passed CI; a manual one must not be a way around that.
  passed="$(gh api "repos/$REPOSITORY/actions/workflows/ci.yml/runs?head_sha=$HEAD_SHA&event=push&status=success" \
    --jq '.total_count')" || refuse "Could not check the CI result of $HEAD_SHA."
  [ "$passed" -gt 0 ] || refuse "CI has not passed for $HEAD_SHA: wait for it, or fix it, before rebuilding."
  decide "$HEAD_SHA" true "Building and deploying $HEAD_SHA."
fi

if image_exists "$HEAD_SHA"; then
  decide "$HEAD_SHA" false "Redeploying the image already built for $HEAD_SHA."
fi

# No image for HEAD is normal after a documentation-only merge: the last deployed image then has the same code.
needed="$("$(dirname "$0")/deploy_needed.sh" "$HEAD_SHA")"
base="$(sed -n 's/^base=//p' <<< "$needed")"
if grep -qx 'deploy=false' <<< "$needed" && [ -n "$base" ] && image_exists "$base"; then
  decide "$base" false "No image for $HEAD_SHA; redeploying $base, the last deployed commit, which has the same code."
fi
refuse "Found no image to redeploy for $HEAD_SHA. Run the workflow again with 'rebuild' checked."
