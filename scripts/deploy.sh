#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_terraform_state
require_command kubectl

TAG="${TAG:-latest}"
BACKEND_URL="$(tf_output ecr_backend_url)"
FRONTEND_URL="$(tf_output ecr_frontend_url)"

echo "Applying namespace, configuration, and Services first..."
# The namespace must exist before namespaced resources, and the Services must
# exist before the frontend nginx pods try to resolve "backend".
kubectl apply -f "$ROOT_DIR/k8s/namespace.yaml"
kubectl apply -f "$ROOT_DIR/k8s/configmap.yaml"
kubectl apply -f "$ROOT_DIR/k8s/backend-service.yaml"
kubectl apply -f "$ROOT_DIR/k8s/frontend-service.yaml"

# First-time deployments need the database Secret before pods can start.
if ! kubectl -n "$NAMESPACE" get secret backend-secret >/dev/null 2>&1; then
  echo "Secret backend-secret not found; creating it from Terraform outputs."
  "$ROOT_DIR/scripts/create-secret.sh"
fi

echo "Applying remaining Kubernetes manifests..."
kubectl apply -f "$ROOT_DIR/k8s/"

echo "Rolling out image tag: $TAG"
kubectl -n "$NAMESPACE" set image deployment/backend "backend=${BACKEND_URL}:${TAG}"
kubectl -n "$NAMESPACE" set image deployment/frontend "frontend=${FRONTEND_URL}:${TAG}"

kubectl -n "$NAMESPACE" annotate deployment/backend \
  "kubernetes.io/change-cause=manual deploy ${TAG}" --overwrite
kubectl -n "$NAMESPACE" annotate deployment/frontend \
  "kubernetes.io/change-cause=manual deploy ${TAG}" --overwrite

kubectl -n "$NAMESPACE" rollout status deployment/backend --timeout=240s
kubectl -n "$NAMESPACE" rollout status deployment/frontend --timeout=240s

echo
kubectl -n "$NAMESPACE" get deployments,pods,hpa,ingress
