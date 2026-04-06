# -----------------------------------------------------------------------------
# Lambda assume-role policy (shared)
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# -----------------------------------------------------------------------------
# Bedrock invoke policy (shared by all Lambdas that call Bedrock)
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "bedrock_invoke" {
  statement {
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = ["*"]
  }
  statement {
    actions   = ["aws-marketplace:Subscribe", "aws-marketplace:ViewSubscriptions"]
    resources = ["*"]
  }
}

# -----------------------------------------------------------------------------
# DynamoDB sessions policy (shared by query Lambda and ECS)
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "dynamodb_sessions" {
  statement {
    actions   = ["dynamodb:PutItem", "dynamodb:GetItem", "dynamodb:Query"]
    resources = [aws_dynamodb_table.sessions.arn]
  }
}

resource "aws_iam_policy" "dynamodb_sessions" {
  name_prefix = "${var.project_name}-dynamodb-sessions-"
  policy      = data.aws_iam_policy_document.dynamodb_sessions.json
}

resource "aws_iam_policy" "bedrock_invoke" {
  name_prefix = "${var.project_name}-bedrock-invoke-"
  policy      = data.aws_iam_policy_document.bedrock_invoke.json
}

# -----------------------------------------------------------------------------
# DB Init Lambda Role
# -----------------------------------------------------------------------------
resource "aws_iam_role" "lambda_db_init" {
  name_prefix        = "${var.project_name}-db-init-"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "db_init_vpc" {
  role       = aws_iam_role.lambda_db_init.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

# -----------------------------------------------------------------------------
# Ingest Lambda Role
# -----------------------------------------------------------------------------
resource "aws_iam_role" "lambda_ingest" {
  name_prefix        = "${var.project_name}-ingest-"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "ingest_vpc" {
  role       = aws_iam_role.lambda_ingest.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy_attachment" "ingest_bedrock" {
  role       = aws_iam_role.lambda_ingest.name
  policy_arn = aws_iam_policy.bedrock_invoke.arn
}

data "aws_iam_policy_document" "ingest_s3" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.documents.arn}/*"]
  }
}

resource "aws_iam_role_policy" "ingest_s3" {
  name_prefix = "s3-read-"
  role        = aws_iam_role.lambda_ingest.id
  policy      = data.aws_iam_policy_document.ingest_s3.json
}

# -----------------------------------------------------------------------------
# Query Lambda Role
# -----------------------------------------------------------------------------
resource "aws_iam_role" "lambda_query" {
  name_prefix        = "${var.project_name}-query-"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "query_vpc" {
  role       = aws_iam_role.lambda_query.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy_attachment" "query_bedrock" {
  role       = aws_iam_role.lambda_query.name
  policy_arn = aws_iam_policy.bedrock_invoke.arn
}

resource "aws_iam_role_policy_attachment" "query_dynamodb" {
  role       = aws_iam_role.lambda_query.name
  policy_arn = aws_iam_policy.dynamodb_sessions.arn
}

# -----------------------------------------------------------------------------
# ECS Task Role
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "ecs_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ecs_task" {
  name_prefix        = "${var.project_name}-ecs-task-"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

resource "aws_iam_role_policy_attachment" "ecs_bedrock" {
  role       = aws_iam_role.ecs_task.name
  policy_arn = aws_iam_policy.bedrock_invoke.arn
}

resource "aws_iam_role_policy_attachment" "ecs_dynamodb" {
  role       = aws_iam_role.ecs_task.name
  policy_arn = aws_iam_policy.dynamodb_sessions.arn
}

# ECS task execution role (for pulling images from ECR, writing logs)
resource "aws_iam_role" "ecs_execution" {
  name_prefix        = "${var.project_name}-ecs-exec-"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

resource "aws_iam_role_policy_attachment" "ecs_execution" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}
