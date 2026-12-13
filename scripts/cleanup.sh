#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_command kubectl
require_command aws
require_terraform_state

REGION="$(tf_output aws_region)"

echo "Deleting the Ingress first so the AWS Load Balancer Controller can remove the ALB..."
kubectl delete -f "$ROOT_DIR/k8s/ingress.yaml" --ignore-not-found || true

echo "Waiting for the ALB to disappear (up to 2 minutes)..."
for _ in $(seq 1 12); do
  count="$(aws elbv2 describe-load-balancers --region "$REGION" \
    --query "length(LoadBalancers[?contains(LoadBalancerName, 'k8s-matchpulse')])" \
    --output text 2>/dev/null || echo 0)"
  if [[ "$count" == "0" ]]; then
    break
  fi
  sleep 10
done

echo "Deleting the remaining Kubernetes resources..."
kubectl delete -f "$ROOT_DIR/k8s/" --ignore-not-found || true

echo "Destroying AWS infrastructure with Terraform..."
terraform -chdir="$TF_DIR" destroy -auto-approve

echo "Cleanup complete. Check the AWS console for any remaining resources."
