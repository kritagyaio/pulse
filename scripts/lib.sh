#!/usr/bin/env bash
# Shared helpers for the scripts in this directory.
# Source it, do not execute it directly: `source "$(dirname "$0")/lib.sh"`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="$ROOT_DIR/infra/terraform"
NAMESPACE="${NAMESPACE:-matchpulse}"

tf_output() {
  terraform -chdir="$TF_DIR" output -raw "$1"
}

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 1
  fi
}

require_terraform_state() {
  require_command terraform
  if ! terraform -chdir="$TF_DIR" output -no-color >/dev/null 2>&1; then
    echo "No Terraform outputs found. Run 'terraform -chdir=infra/terraform apply' first." >&2
    exit 1
  fi
}

use_cluster() {
  require_command aws
  require_command kubectl
  aws eks update-kubeconfig \
    --name "$(tf_output cluster_name)" \
    --region "$(tf_output aws_region)"
  kubectl config set-context --current --namespace="$NAMESPACE" >/dev/null 2>&1 || true
}
