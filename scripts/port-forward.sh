#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_command kubectl

LOCAL_PORT="${LOCAL_PORT:-8081}"
echo "Forwarding http://localhost:${LOCAL_PORT} -> frontend Service (nginx -> backend)"
echo "Press Ctrl+C to stop."
kubectl -n "$NAMESPACE" port-forward svc/frontend "${LOCAL_PORT}:8080"
