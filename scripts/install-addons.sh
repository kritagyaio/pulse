#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_terraform_state
require_command helm
use_cluster

CLUSTER_NAME="$(tf_output cluster_name)"
REGION="$(tf_output aws_region)"
VPC_ID="$(tf_output vpc_id)"
ALB_ROLE_ARN="$(tf_output alb_controller_role_arn)"

echo "Installing AWS Load Balancer Controller..."
helm repo add eks https://aws.github.io/eks-charts >/dev/null
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/ >/dev/null
helm repo update >/dev/null

helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  --namespace kube-system \
  --set clusterName="$CLUSTER_NAME" \
  --set region="$REGION" \
  --set vpcId="$VPC_ID" \
  --set replicaCount=2 \
  --set serviceAccount.create=true \
  --set serviceAccount.name=aws-load-balancer-controller \
  --set "serviceAccount.annotations.eks\.amazonaws\.com/role-arn=${ALB_ROLE_ARN}" \
  --wait

echo "Installing metrics-server (required by the HorizontalPodAutoscaler)..."
helm upgrade --install metrics-server metrics-server/metrics-server \
  --namespace kube-system \
  --set replicas=2 \
  --set 'args[0]=--kubelet-insecure-tls' \
  --wait

kubectl -n kube-system rollout status deployment/aws-load-balancer-controller
kubectl -n kube-system rollout status deployment/metrics-server
echo "Cluster add-ons are ready."
