#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_terraform_state
require_command kubectl

# The namespace must exist before the Secret.
kubectl apply -f "$ROOT_DIR/k8s/namespace.yaml"

# Read the generated database credentials from Terraform outputs and store
# them directly in the cluster. Nothing sensitive is written to the repo.
kubectl -n "$NAMESPACE" create secret generic backend-secret \
  --from-literal=PGHOST="$(tf_output rds_address)" \
  --from-literal=PGPORT="$(tf_output rds_port)" \
  --from-literal=PGUSER="$(tf_output db_username)" \
  --from-literal=PGPASSWORD="$(tf_output db_password)" \
  --from-literal=PGDATABASE="$(tf_output db_name)" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "Applied Secret backend-secret in namespace $NAMESPACE"
