#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_command kubectl
require_command curl

INGRESS_HOST="$(kubectl get ingress matchpulse -n "$NAMESPACE" \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"

if [[ -n "$INGRESS_HOST" ]]; then
  echo "Application URL: http://${INGRESS_HOST}"
  echo
  echo "GET /healthz"
  curl -fsS "http://${INGRESS_HOST}/healthz" || echo "  (not ready yet)"
  echo
  echo "GET /api/stats"
  curl -fsS "http://${INGRESS_HOST}/api/stats" || echo "  (not ready yet)"
  echo
else
  echo "Ingress has no address yet."
fi

echo
echo "----- Pods -----"
kubectl -n "$NAMESPACE" get pods -o wide
echo "----- Autoscalers -----"
kubectl -n "$NAMESPACE" get hpa
echo "----- Ingress -----"
kubectl -n "$NAMESPACE" get ingress
