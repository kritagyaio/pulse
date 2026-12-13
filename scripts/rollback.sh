#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_command kubectl

TARGET="${1:-all}"

undo() {
  local deployment="$1"
  echo "Rolling back deployment/$deployment"
  kubectl -n "$NAMESPACE" rollout undo "deployment/$deployment"
  kubectl -n "$NAMESPACE" rollout status "deployment/$deployment" --timeout=180s
  kubectl -n "$NAMESPACE" rollout history "deployment/$deployment"
}

case "$TARGET" in
  all)
    undo backend
    undo frontend
    ;;
  backend | frontend)
    undo "$TARGET"
    ;;
  *)
    echo "Usage: $0 [all|backend|frontend]" >&2
    exit 1
    ;;
esac
