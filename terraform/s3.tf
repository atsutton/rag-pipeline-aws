# -----------------------------------------------------------------------------
# S3 Bucket for document uploads
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "documents" {
  bucket_prefix = "${var.project_name}-docs-"
  force_destroy = true

  tags = { Name = "${var.project_name}-docs" }
}

resource "aws_s3_bucket_versioning" "documents" {
  bucket = aws_s3_bucket.documents.id

  versioning_configuration {
    status = "Enabled"
  }
}

# -----------------------------------------------------------------------------
# S3 → Lambda event notification (triggers ingestion)
# -----------------------------------------------------------------------------
resource "aws_s3_bucket_notification" "document_upload" {
  bucket = aws_s3_bucket.documents.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.ingest.arn
    events              = ["s3:ObjectCreated:*"]
  }

  depends_on = [aws_lambda_permission.s3_invoke_ingest]
}
