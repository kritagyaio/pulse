#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_terraform_state
use_cluster

echo "kubectl is now pointed at cluster: $(tf_output cluster_name)"
kubectl get nodes
