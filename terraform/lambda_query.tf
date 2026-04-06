# -----------------------------------------------------------------------------
# Query Lambda — embed query → pgvector search → Bedrock LLM → response
# -----------------------------------------------------------------------------
data "archive_file" "query" {
  type        = "zip"
  output_path = "${path.module}/../build/query.zip"
  source_dir  = "${path.module}/../lambdas/query"
}

resource "aws_lambda_function" "query" {
  function_name    = "${var.project_name}-query"
  role             = aws_iam_role.lambda_query.arn
  handler          = "handler.handler"
  runtime          = "python3.12"
  architectures    = ["x86_64"]
  timeout          = 30
  memory_size      = 512
  filename         = data.archive_file.query.output_path
  source_code_hash = data.archive_file.query.output_base64sha256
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
      EMBEDDING_MODEL_ID  = var.embedding_model_id
      LLM_MODEL_ID        = var.llm_model_id
      SESSIONS_TABLE_NAME = aws_dynamodb_table.sessions.name
      SESSION_TTL_DAYS    = "7"
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.query_vpc,
    aws_iam_role_policy_attachment.query_bedrock,
    aws_iam_role_policy_attachment.query_dynamodb,
    aws_lambda_invocation.db_init,
  ]
}
