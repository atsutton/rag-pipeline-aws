#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "=== RAG Pipeline Deploy ==="

# 1. Build Lambda layer
echo ""
echo "--- Step 1: Build Lambda layer ---"
"$SCRIPT_DIR/build_layer.sh"

# 2. Copy shared modules into each Lambda directory and service directory
echo ""
echo "--- Step 2: Package Lambda functions + service ---"
for fn in ingest query db_init; do
  cp "$PROJECT_DIR/lambdas/shared/db.py" "$PROJECT_DIR/lambdas/$fn/"
  cp "$PROJECT_DIR/lambdas/shared/embeddings.py" "$PROJECT_DIR/lambdas/$fn/"
  cp "$PROJECT_DIR/lambdas/shared/chunker.py" "$PROJECT_DIR/lambdas/$fn/"
  echo "  Packaged: $fn"
done

# Copy shared modules needed by the ECS service
cp "$PROJECT_DIR/lambdas/shared/db.py" "$PROJECT_DIR/service/"
cp "$PROJECT_DIR/lambdas/shared/embeddings.py" "$PROJECT_DIR/service/"
cp "$PROJECT_DIR/lambdas/shared/sessions.py" "$PROJECT_DIR/service/"
echo "  Packaged: service"

# Also copy sessions.py into query Lambda
cp "$PROJECT_DIR/lambdas/shared/sessions.py" "$PROJECT_DIR/lambdas/query/"
echo "  Packaged: query/sessions.py"

# 3. Terraform init + apply (creates ECR, Cognito, CloudFront, etc.)
echo ""
echo "--- Step 3: Terraform apply ---"
cd "$PROJECT_DIR/terraform"
terraform init -input=false
terraform apply "$@"

# 4. Read Terraform outputs
echo ""
echo "--- Step 4: Reading Terraform outputs ---"
ECR_REPO=$(terraform output -raw ecr_repository_url)
CF_DIST_ID=$(terraform output -raw cloudfront_distribution_id)
CF_URL=$(terraform output -raw cloudfront_url)
S3_BUCKET=$(terraform output -raw s3_frontend_bucket)
COGNITO_POOL_ID=$(terraform output -raw cognito_user_pool_id)
COGNITO_CLIENT_ID=$(terraform output -raw cognito_client_id)
AWS_REGION=$(terraform output -raw aws_region 2>/dev/null || echo "us-east-1")

# 5. Build and push Docker image to ECR
echo ""
echo "--- Step 5: Build and push Docker image ---"
AWS_ACCOUNT_ID=$(echo "$ECR_REPO" | cut -d. -f1)
ECR_REGISTRY="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"

aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$ECR_REGISTRY"

docker build --platform linux/amd64 -t "$ECR_REPO:latest" "$PROJECT_DIR/service/"
docker push "$ECR_REPO:latest"
echo "  Pushed: $ECR_REPO:latest"

# 6. Force new ECS deployment with the pushed image
echo ""
echo "--- Step 6: Update ECS service ---"
CLUSTER_NAME=$(aws ecs list-clusters --region "$AWS_REGION" --query "clusterArns[?contains(@, 'rag-pipeline')]" --output text | xargs -I{} basename {})
SERVICE_NAME=$(aws ecs list-services --cluster "$CLUSTER_NAME" --region "$AWS_REGION" --query "serviceArns[0]" --output text | xargs -I{} basename {})
aws ecs update-service --cluster "$CLUSTER_NAME" --service "$SERVICE_NAME" --force-new-deployment --region "$AWS_REGION" > /dev/null
echo "  ECS service update triggered"

# 7. Build frontend
echo ""
echo "--- Step 7: Build frontend ---"
cd "$PROJECT_DIR/frontend"
npm install --silent
VITE_COGNITO_USER_POOL_ID="$COGNITO_POOL_ID" \
VITE_COGNITO_CLIENT_ID="$COGNITO_CLIENT_ID" \
VITE_API_BASE_URL="" \
npm run build

# 8. Sync frontend to S3 and invalidate CloudFront
echo ""
echo "--- Step 8: Deploy frontend ---"
aws s3 sync "$PROJECT_DIR/frontend/dist/" "s3://$S3_BUCKET/" --delete --region "$AWS_REGION"
aws cloudfront create-invalidation --distribution-id "$CF_DIST_ID" --paths "/*" --region "$AWS_REGION" > /dev/null
echo "  Frontend deployed and cache invalidated"

echo ""
echo "=== Deploy complete ==="
echo "  Frontend: $CF_URL"
cd "$PROJECT_DIR/terraform"
terraform output
