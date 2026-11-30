#!/usr/bin/env bash
# Read-only smoke tests, safe to run against CI containers AND production.
#
# Usage: smoke-test.sh <api-base-url> [web-url]
#   e.g. smoke-test.sh http://localhost:5000/api/v1 http://localhost:3000
set -euo pipefail

API_URL="${1:?API base URL required, e.g. https://api.example.com/api/v1}"
WEB_URL="${2:-}"
# Render free instances sleep when idle and can take ~60s to wake up.
WAIT_SECONDS="${SMOKE_WAIT_SECONDS:-180}"

failures=0
pass() { echo "  ✅ $1"; }
fail() { echo "  ❌ $1"; failures=$((failures + 1)); }

wait_for() {
  local url="$1" deadline=$((SECONDS + WAIT_SECONDS))
  echo "⏳ Waiting for ${url}"
  until curl -fsS -o /dev/null --max-time 10 "$url"; do
    if ((SECONDS >= deadline)); then
      echo "❌ ${url} did not become healthy within ${WAIT_SECONDS}s"
      exit 1
    fi
    sleep 5
  done
}

# expect_status <name> <url> <status> [jq-filter that must output "true"]
expect_status() {
  local name="$1" url="$2" expected="$3" filter="${4:-}" body status
  body="$(mktemp)"
  status="$(curl -sS -o "$body" -w '%{http_code}' --max-time 20 "$url" || echo 000)"
  if [[ "$status" != "$expected" ]]; then
    fail "${name}: expected HTTP ${expected}, got ${status}"
  elif [[ -n "$filter" ]] && [[ "$(jq -r "$filter" "$body" 2>/dev/null)" != "true" ]]; then
    fail "${name}: response body failed check '${filter}'"
  else
    pass "${name} (${status})"
  fi
  rm -f "$body"
}

wait_for "${API_URL}/health"

echo "🔎 API checks against ${API_URL}"
expect_status "health is UP"            "${API_URL}/health"           200 '.success and .data.status == "UP"'
expect_status "store config"            "${API_URL}/store"            200 '.success and (.data.storeName | length > 0)'
expect_status "categories list"         "${API_URL}/categories"       200 '.success and (.data | type == "array")'
expect_status "products paginated"      "${API_URL}/products?limit=1" 200 '.success and (.meta.total >= 0)'
expect_status "validation rejects bad input" "${API_URL}/products?page=0" 400 '.success == false and .error.code == "VALIDATION_ERROR"'
expect_status "unknown route is 404"    "${API_URL}/__smoke_missing__" 404 '.success == false and .error.code == "NOT_FOUND"'

if [[ -n "$WEB_URL" ]]; then
  wait_for "$WEB_URL"
  echo "🔎 Web checks against ${WEB_URL}"
  page="$(curl -fsS --max-time 30 "$WEB_URL" || true)"
  if grep -q '<html' <<<"$page"; then
    pass "home page renders HTML"
  else
    fail "home page did not render HTML"
  fi
  # The hero title only exists in the API, so finding it proves SSR reached the backend.
  hero_title="$(curl -fsS --max-time 20 "${API_URL}/store" | jq -r '.data.heroTitle // empty' || true)"
  if [[ -n "$hero_title" ]] && grep -qF "$hero_title" <<<"$page"; then
    pass "home page shows data loaded from the API (SSR)"
  else
    fail "home page is missing store data — is NUXT_PUBLIC_API_BASE_URL correct?"
  fi
fi

if ((failures > 0)); then
  echo "💥 ${failures} smoke check(s) failed"
  exit 1
fi
echo "🎉 All smoke checks passed"
