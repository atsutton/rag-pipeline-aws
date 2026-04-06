#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "=== RAG Pipeline Teardown ==="

# Clean up ECR images (required before terraform destroy can delete the repo)
echo ""
echo "--- Cleaning ECR images ---"
cd "$PROJECT_DIR/terraform"
ECR_REPO=$(terraform output -raw ecr_repository_url 2>/dev/null || true)
if [ -n "$ECR_REPO" ]; then
  REPO_NAME=$(echo "$ECR_REPO" | cut -d/ -f2)
  AWS_REGION=$(terraform output -raw aws_region 2>/dev/null || echo "us-east-1")
  IMAGE_IDS=$(aws ecr list-images --repository-name "$REPO_NAME" --region "$AWS_REGION" --query 'imageIds[*]' --output json 2>/dev/null || echo "[]")
  if [ "$IMAGE_IDS" != "[]" ] && [ -n "$IMAGE_IDS" ]; then
    aws ecr batch-delete-image --repository-name "$REPO_NAME" --region "$AWS_REGION" --image-ids "$IMAGE_IDS" > /dev/null 2>&1 || true
    echo "  ECR images deleted"
  else
    echo "  No ECR images to clean"
  fi
else
  echo "  No ECR repo found (skipping)"
fi

# Terraform destroy
echo ""
echo "--- Terraform destroy ---"
terraform destroy "$@"

# Clean up build artifacts
echo ""
echo "--- Cleaning build artifacts ---"
# Docker creates files as root; use a container to clean them
if [ -d "$PROJECT_DIR/build" ]; then
  docker run --rm -v "$PROJECT_DIR/build:/build" alpine rm -rf /build/layer
  rm -rf "$PROJECT_DIR/build"
fi

# Remove copied shared modules from Lambda dirs
for fn in ingest query db_init; do
  rm -f "$PROJECT_DIR/lambdas/$fn/db.py"
  rm -f "$PROJECT_DIR/lambdas/$fn/embeddings.py"
  rm -f "$PROJECT_DIR/lambdas/$fn/chunker.py"
done
rm -f "$PROJECT_DIR/lambdas/query/sessions.py"

# Remove copied shared modules from service dir
rm -f "$PROJECT_DIR/service/db.py"
rm -f "$PROJECT_DIR/service/embeddings.py"
rm -f "$PROJECT_DIR/service/sessions.py"

# Clean frontend build artifacts
rm -rf "$PROJECT_DIR/frontend/dist"
rm -rf "$PROJECT_DIR/frontend/node_modules"

echo ""
echo "=== Teardown complete ==="
