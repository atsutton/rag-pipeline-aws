# -----------------------------------------------------------------------------
# Shared Lambda Layer (psycopg2-binary, pypdf)
# -----------------------------------------------------------------------------
resource "aws_lambda_layer_version" "shared_deps" {
  layer_name          = "${var.project_name}-shared-deps"
  filename            = "${path.module}/../build/layer.zip"
  source_code_hash    = filebase64sha256("${path.module}/../build/layer.zip")
  compatible_runtimes = ["python3.12"]
  compatible_architectures = ["x86_64"]

  description = "Shared Python dependencies: psycopg2-binary, pypdf"
}
