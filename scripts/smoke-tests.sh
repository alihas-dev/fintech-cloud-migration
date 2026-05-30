#!/usr/bin/env bash
# Smoke Tests — verifies deployment health after release

set -euo pipefail

ENVIRONMENT="${1:-staging}"
BASE_URL="${2:-https://fintech-${ENVIRONMENT}.example.com}"

GREEN='\033[0;32m'; RED='\033[0;31m'; NC='\033[0m'
pass() { echo -e "${GREEN}[PASS]${NC} $*"; }
fail() { echo -e "${RED}[FAIL]${NC} $*"; exit 1; }

echo "Running smoke tests against: $BASE_URL"
echo "────────────────────────────────────────"

# Health check
STATUS=$(curl -s -o /dev/null -w "%{http_code}" "$BASE_URL/health/live")
[[ "$STATUS" == "200" ]] && pass "Liveness endpoint" || fail "Liveness endpoint returned $STATUS"

# Readiness check
STATUS=$(curl -s -o /dev/null -w "%{http_code}" "$BASE_URL/health/ready")
[[ "$STATUS" == "200" ]] && pass "Readiness endpoint" || fail "Readiness endpoint returned $STATUS"

# Metrics endpoint
STATUS=$(curl -s -o /dev/null -w "%{http_code}" "$BASE_URL/metrics")
[[ "$STATUS" == "200" ]] && pass "Metrics endpoint" || fail "Metrics endpoint returned $STATUS"

echo "────────────────────────────────────────"
echo -e "${GREEN}All smoke tests passed!${NC}"
