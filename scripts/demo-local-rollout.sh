#!/usr/bin/env bash
# Local Kubernetes rollout/rollback demo using kind. No AWS account required.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

CLUSTER="${CLUSTER:-matchpulse-demo}"
CONTEXT="kind-${CLUSTER}"

require_command docker
require_command kind
require_command kubectl

use_demo_context() {
  kubectl config use-context "$CONTEXT" >/dev/null
}

cluster_exists() {
  kind get clusters 2>/dev/null | grep -qx "$CLUSTER"
}

show_status() {
  echo
  echo "== Backend pods and images =="
  kubectl -n "$NAMESPACE" get pods -l app=backend \
    -o custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image,READY:.status.containerStatuses[0].ready \
    --no-headers
  echo
  echo "== ReplicaSets =="
  kubectl -n "$NAMESPACE" get rs -l app=backend
  echo
  echo "== Rollout history =="
  kubectl -n "$NAMESPACE" rollout history deployment/backend
  echo
  echo "App URL after port-forward: http://localhost:8081"
  echo "Live stats: curl -s localhost:8081/api/stats"
}

up() {
  if cluster_exists; then
    echo "Cluster '$CLUSTER' already exists; reusing it."
  else
    echo "Creating kind cluster '$CLUSTER'..."
    kind create cluster --name "$CLUSTER" --wait 180s
  fi
  use_demo_context

  echo
  echo "Building backend and frontend images..."
  docker build -q -t matchpulse-backend:demo-v1 "$ROOT_DIR/backend"
  docker tag matchpulse-backend:demo-v1 matchpulse-backend:demo-v2
  docker tag matchpulse-backend:demo-v1 matchpulse-backend:latest
  docker build -q -t matchpulse-frontend:demo-v1 "$ROOT_DIR/frontend"
  docker tag matchpulse-frontend:demo-v1 matchpulse-frontend:latest

  if ! docker image inspect postgres:16-alpine >/dev/null 2>&1; then
    docker pull postgres:16-alpine
  fi

  echo "Loading images into kind..."
  kind load docker-image \
    matchpulse-backend:latest \
    matchpulse-backend:demo-v2 \
    matchpulse-frontend:latest \
    postgres:16-alpine \
    --name "$CLUSTER"

  echo
  echo "Deploying PostgreSQL and application..."
  kubectl apply -f "$ROOT_DIR/k8s/namespace.yaml"
  kubectl apply -f "$ROOT_DIR/k8s/configmap.yaml"
  # kind's PostgreSQL has no TLS, so turn off the RDS-style SSL requirement.
  kubectl -n "$NAMESPACE" patch configmap backend-config \
    --type merge -p '{"data":{"PGSSLMODE":"disable"}}'

  kubectl -n "$NAMESPACE" create secret generic backend-secret \
    --from-literal=PGHOST=db \
    --from-literal=PGPORT=5432 \
    --from-literal=PGUSER=matchpulse \
    --from-literal=PGPASSWORD=matchpulse \
    --from-literal=PGDATABASE=matchpulse \
    --dry-run=client -o yaml | kubectl apply -f -

  kubectl apply -f - <<'YAML'
apiVersion: v1
kind: Secret
metadata:
  name: db-credentials
  namespace: matchpulse
type: Opaque
stringData:
  POSTGRES_USER: matchpulse
  POSTGRES_PASSWORD: matchpulse
  POSTGRES_DB: matchpulse
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: db
  namespace: matchpulse
spec:
  replicas: 1
  selector:
    matchLabels:
      app: db
  template:
    metadata:
      labels:
        app: db
    spec:
      containers:
        - name: postgres
          image: postgres:16-alpine
          imagePullPolicy: IfNotPresent
          envFrom:
            - secretRef:
                name: db-credentials
          ports:
            - containerPort: 5432
          readinessProbe:
            exec:
              command: ["pg_isready", "-U", "matchpulse", "-d", "matchpulse"]
            initialDelaySeconds: 5
            periodSeconds: 5
          resources:
            requests:
              cpu: 50m
              memory: 64Mi
            limits:
              cpu: 200m
              memory: 256Mi
---
apiVersion: v1
kind: Service
metadata:
  name: db
  namespace: matchpulse
spec:
  selector:
    app: db
  ports:
    - port: 5432
      targetPort: 5432
YAML

  kubectl -n "$NAMESPACE" rollout status deployment/db --timeout=120s

  # Namespace and Services first so nginx can resolve "backend" on startup.
  kubectl apply -f "$ROOT_DIR/k8s/backend-service.yaml"
  kubectl apply -f "$ROOT_DIR/k8s/frontend-service.yaml"
  kubectl apply -f "$ROOT_DIR/k8s/backend-deployment.yaml"
  kubectl apply -f "$ROOT_DIR/k8s/frontend-deployment.yaml"

  # Start the demo on v1 so the later rollout has a clear version change.
  kubectl -n "$NAMESPACE" set env deployment/backend APP_VERSION=v1
  kubectl -n "$NAMESPACE" rollout status deployment/backend --timeout=180s
  kubectl -n "$NAMESPACE" rollout status deployment/frontend --timeout=120s
  sleep 3

  show_status
  echo
  echo "Next: in another terminal run"
  echo "  kubectl -n $NAMESPACE port-forward svc/frontend 8081:8080"
}

rollout() {
  use_demo_context
  echo "Rolling out backend v2 (image tag + APP_VERSION change)..."
  kubectl -n "$NAMESPACE" patch deployment backend --type=strategic -p \
    '{"spec":{"template":{"spec":{"containers":[{"name":"backend","image":"matchpulse-backend:demo-v2","env":[{"name":"APP_VERSION","value":"v2"}]}]}}}}'
  kubectl -n "$NAMESPACE" rollout status deployment/backend --timeout=180s
  sleep 3
  show_status
  echo
  echo "Check the new version: curl -s localhost:8081/api/stats"
}

rollback() {
  use_demo_context
  echo "Rolling back backend to the previous revision..."
  kubectl -n "$NAMESPACE" rollout undo deployment/backend
  kubectl -n "$NAMESPACE" rollout status deployment/backend --timeout=180s
  sleep 3
  show_status
  echo
  echo "Check the restored version: curl -s localhost:8081/api/stats"
}

down() {
  echo "Deleting kind cluster '$CLUSTER'..."
  kind delete cluster --name "$CLUSTER"
}

case "${1:-help}" in
  up) up ;;
  rollout) rollout ;;
  rollback) rollback ;;
  status)
    use_demo_context
    show_status
    ;;
  down) down ;;
  *)
    cat <<EOF
Usage: $0 <command>

  up        Create kind cluster, build/load images, deploy app, start on v1
  rollout   Change backend to v2 and wait for the rolling update
  rollback  Undo the backend Deployment to the previous revision
  status    Show backend pods, ReplicaSets, and rollout history
  down      Delete the kind cluster

Environment overrides:
  CLUSTER=matchpulse-demo   kind cluster name
  NAMESPACE=matchpulse      Kubernetes namespace

No AWS resources are created. Requires docker, kind, and kubectl.
EOF
    ;;
esac
