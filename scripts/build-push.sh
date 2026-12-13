#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

require_terraform_state
require_command aws
require_command docker

REGION="$(tf_output aws_region)"
TAG="${TAG:-$(date +%Y%m%d-%H%M%S)}"
BACKEND_URL="$(tf_output ecr_backend_url)"
REGISTRY="${BACKEND_URL%%/*}"

echo "Logging in to ECR registry $REGISTRY"
aws ecr get-login-password --region "$REGION" \
  | docker login --username AWS --password-stdin "$REGISTRY"

for service in backend frontend; do
  repository_url="$(tf_output "ecr_${service}_url")"
  image="${repository_url}:${TAG}"
  echo "Building $service -> $image"
  docker build -t "$image" "$ROOT_DIR/$service"
  docker push "$image"

  # "latest" is convenient for manual demos; CI always deploys the SHA tag.
  docker tag "$image" "${repository_url}:latest"
  docker push "${repository_url}:latest"
done

echo
echo "Pushed image tag: $TAG"
echo "Deploy it with: TAG=$TAG ./scripts/deploy.sh"
