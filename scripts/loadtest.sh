#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_command kubectl

if ! command -v k6 >/dev/null 2>&1; then
  cat >&2 <<'EOF'
k6 is not installed.

Install it, then run this script again:
  macOS:   brew install k6
  Linux:   sudo apt-get install k6   (or https://k6.io/docs/get-started/installation/)
  Docker:  docker run --rm -i grafana/k6 run - < loadtest/loadtest.js
EOF
  exit 1
fi

if [[ -z "${BASE_URL:-}" ]]; then
  INGRESS_HOST="$(kubectl get ingress matchpulse -n "$NAMESPACE" \
    -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
  if [[ -z "$INGRESS_HOST" ]]; then
    echo "Ingress has no address yet. Wait for the ALB, or set BASE_URL explicitly." >&2
    exit 1
  fi
  BASE_URL="http://${INGRESS_HOST}"
fi

echo "Load testing $BASE_URL"
echo "A background sampler records HPA behaviour so you can attach real output as evidence."

WATCH_LOG="$(mktemp)"
(
  while true; do
    kubectl get hpa backend -n "$NAMESPACE" --no-headers 2>/dev/null || true
    sleep 10
  done
) >"$WATCH_LOG" 2>&1 &
WATCH_PID=$!
trap 'kill "$WATCH_PID" 2>/dev/null || true' EXIT

k6 run -e "BASE_URL=$BASE_URL" "$ROOT_DIR/loadtest/loadtest.js"

echo
echo "----- HPA samples during the load test -----"
cat "$WATCH_LOG"
echo "----- Current state -----"
kubectl get hpa,pods -n "$NAMESPACE" -o wide
