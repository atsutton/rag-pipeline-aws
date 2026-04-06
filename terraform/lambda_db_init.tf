# -----------------------------------------------------------------------------
# DB Init Lambda — runs once at deploy to create pgvector schema
# -----------------------------------------------------------------------------
data "archive_file" "db_init" {
  type        = "zip"
  output_path = "${path.module}/../build/db_init.zip"
  source_dir  = "${path.module}/../lambdas/db_init"
}

resource "aws_lambda_function" "db_init" {
  function_name    = "${var.project_name}-db-init"
  role             = aws_iam_role.lambda_db_init.arn
  handler          = "handler.handler"
  runtime          = "python3.12"
  architectures    = ["x86_64"]
  timeout          = 30
  memory_size      = 256
  filename         = data.archive_file.db_init.output_path
  source_code_hash = data.archive_file.db_init.output_base64sha256
  layers           = [aws_lambda_layer_version.shared_deps.arn]

  vpc_config {
    subnet_ids         = [aws_subnet.private_a.id]
    security_group_ids = [aws_security_group.lambda.id]
  }

  environment {
    variables = {
      DB_HOST     = aws_db_instance.postgres.address
      DB_PORT     = tostring(aws_db_instance.postgres.port)
      DB_NAME     = var.db_name
      DB_USER     = var.db_username
      DB_PASSWORD = random_password.db_password.result
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.db_init_vpc,
    aws_db_instance.postgres,
  ]
}

# Invoke the DB init Lambda once after creation
resource "aws_lambda_invocation" "db_init" {
  function_name = aws_lambda_function.db_init.function_name
  input         = jsonencode({})

  depends_on = [aws_lambda_function.db_init]
}
