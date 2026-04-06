output "api_endpoint" {
  description = "Query API endpoint URL"
  value       = "${aws_apigatewayv2_api.query.api_endpoint}/query"
}

output "s3_bucket_name" {
  description = "S3 bucket name for document uploads"
  value       = aws_s3_bucket.documents.id
}

output "rds_endpoint" {
  description = "RDS PostgreSQL endpoint (for debugging)"
  value       = aws_db_instance.postgres.endpoint
}

output "db_init_result" {
  description = "Result of the DB initialization Lambda invocation"
  value       = aws_lambda_invocation.db_init.result
}

output "cloudfront_url" {
  description = "CloudFront distribution URL (frontend)"
  value       = "https://${aws_cloudfront_distribution.main.domain_name}"
}

output "cognito_user_pool_id" {
  description = "Cognito User Pool ID"
  value       = aws_cognito_user_pool.main.id
}

output "cognito_client_id" {
  description = "Cognito App Client ID"
  value       = aws_cognito_user_pool_client.spa.id
}

output "s3_frontend_bucket" {
  description = "S3 bucket name for frontend assets"
  value       = aws_s3_bucket.frontend.id
}

output "ecr_repository_url" {
  description = "ECR repository URL for the query service"
  value       = aws_ecr_repository.query_service.repository_url
}

output "cloudfront_distribution_id" {
  description = "CloudFront distribution ID (for cache invalidation)"
  value       = aws_cloudfront_distribution.main.id
}

output "aws_region" {
  description = "AWS region"
  value       = var.aws_region
}
