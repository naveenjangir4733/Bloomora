#!/usr/bin/env bash
# Deploys an exact commit to a Render service and blocks until it is live (or fails).
#
# Usage: render-deploy.sh <service-id> <commit-sha>
# Env:   RENDER_API_KEY (required), DEPLOY_TIMEOUT_SECONDS (default 1200)
set -euo pipefail

SERVICE_ID="${1:?Render service id required (srv-...)}"
COMMIT_SHA="${2:?commit SHA required}"
: "${RENDER_API_KEY:?RENDER_API_KEY must be set}"
TIMEOUT="${DEPLOY_TIMEOUT_SECONDS:-1200}"
API="https://api.render.com/v1"

render_api() {
  curl -fsS --retry 3 --retry-all-errors --max-time 30 \
    -H "Authorization: Bearer ${RENDER_API_KEY}" \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    "$@"
}

echo "🚀 Triggering deploy of ${COMMIT_SHA:0:7} to ${SERVICE_ID}"
# Pinning commitId guarantees we ship exactly the commit that passed CI.
DEPLOY_ID="$(render_api -X POST "${API}/services/${SERVICE_ID}/deploys" \
  -d "{\"commitId\": \"${COMMIT_SHA}\", \"clearCache\": \"do_not_clear\"}" | jq -r '.id')"

if [[ -z "$DEPLOY_ID" || "$DEPLOY_ID" == "null" ]]; then
  echo "❌ Render did not return a deploy id"
  exit 1
fi
echo "📦 Deploy ${DEPLOY_ID} started — https://dashboard.render.com/web/${SERVICE_ID}/deploys/${DEPLOY_ID}"

deadline=$((SECONDS + TIMEOUT))
last_status=""
while ((SECONDS < deadline)); do
  status="$(render_api "${API}/services/${SERVICE_ID}/deploys/${DEPLOY_ID}" | jq -r '.status')"
  if [[ "$status" != "$last_status" ]]; then
    echo "   status: ${status}"
    last_status="$status"
  fi
  case "$status" in
    live)
      echo "✅ Deploy is live"
      exit 0
      ;;
    build_failed | update_failed | pre_deploy_failed | canceled | deactivated)
      echo "❌ Deploy ended with status '${status}' — check the Render logs above."
      exit 1
      ;;
  esac
  sleep 15
done

echo "❌ Timed out after ${TIMEOUT}s waiting for deploy ${DEPLOY_ID}"
exit 1
