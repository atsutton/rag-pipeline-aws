# -----------------------------------------------------------------------------
# DynamoDB table for conversation sessions
# -----------------------------------------------------------------------------
resource "aws_dynamodb_table" "sessions" {
  name         = "${var.project_name}-sessions"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "session_id"
  range_key    = "turn_index"

  attribute {
    name = "session_id"
    type = "S"
  }

  attribute {
    name = "turn_index"
    type = "N"
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  tags = { Name = "${var.project_name}-sessions" }
}
