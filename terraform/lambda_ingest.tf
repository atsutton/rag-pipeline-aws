# -----------------------------------------------------------------------------
# Ingestion Lambda — S3 event → parse → chunk → embed → insert
# -----------------------------------------------------------------------------
data "archive_file" "ingest" {
  type        = "zip"
  output_path = "${path.module}/../build/ingest.zip"
  source_dir  = "${path.module}/../lambdas/ingest"
}

resource "aws_lambda_function" "ingest" {
  function_name    = "${var.project_name}-ingest"
  role             = aws_iam_role.lambda_ingest.arn
  handler          = "handler.handler"
  runtime          = "python3.12"
  architectures    = ["x86_64"]
  timeout          = 120
  memory_size      = 512
  filename         = data.archive_file.ingest.output_path
  source_code_hash = data.archive_file.ingest.output_base64sha256
  layers           = [aws_lambda_layer_version.shared_deps.arn]

  vpc_config {
    subnet_ids         = [aws_subnet.private_a.id]
    security_group_ids = [aws_security_group.lambda.id]
  }

  environment {
    variables = {
      DB_HOST            = aws_db_instance.postgres.address
      DB_PORT            = tostring(aws_db_instance.postgres.port)
      DB_NAME            = var.db_name
      DB_USER            = var.db_username
      DB_PASSWORD        = random_password.db_password.result
      EMBEDDING_MODEL_ID = var.embedding_model_id
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.ingest_vpc,
    aws_iam_role_policy_attachment.ingest_bedrock,
    aws_iam_role_policy.ingest_s3,
    aws_lambda_invocation.db_init,
  ]
}

# Permission for S3 to invoke the ingest Lambda
resource "aws_lambda_permission" "s3_invoke_ingest" {
  statement_id  = "AllowS3Invoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.ingest.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.documents.arn
}
