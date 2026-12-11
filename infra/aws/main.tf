terraform {
  required_version = ">= 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project   = "notkutusu"
      ManagedBy = "terraform"
      Stack     = "aws"
    }
  }
}

# Read-only use of GCP: looks up the API identity, URL and shared secret.
provider "google" {
  project = var.gcp_project
  region  = var.gcp_region
}

data "aws_caller_identity" "current" {}

data "google_service_account" "api" {
  account_id = "api-runtime"
}

data "google_cloud_run_v2_service" "api" {
  name     = "notkutusu-api"
  location = var.gcp_region
}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  bucket_name  = "notkutusu-uploads-${local.account_id}"
  lambda_name  = "notkutusu-processor"
  callback_url = "${data.google_cloud_run_v2_service.api.uri}/internal/files/processed"
}

# ---------- Uploads bucket (private) ----------
resource "aws_s3_bucket" "uploads" {
  bucket        = local.bucket_name
  force_destroy = true # allows `terraform destroy` after the demo
}

resource "aws_s3_bucket_public_access_block" "uploads" {
  bucket                  = aws_s3_bucket.uploads.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_cors_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  cors_rule {
    allowed_methods = ["PUT", "GET"]
    allowed_origins = var.allowed_origins
    allowed_headers = ["*"]
    expose_headers  = ["ETag"]
    max_age_seconds = 3000
  }
}

# ---------- Shared callback secret (copied from GCP Secret Manager) ----------
# Ephemeral read + write-only write: the value never lands in Terraform state.
ephemeral "google_secret_manager_secret_version" "callback_hmac" {
  secret = "callback-hmac"
}

resource "aws_secretsmanager_secret" "callback_hmac" {
  name                    = "notkutusu/callback-hmac"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "callback_hmac" {
  secret_id                = aws_secretsmanager_secret.callback_hmac.id
  secret_string_wo         = ephemeral.google_secret_manager_secret_version.callback_hmac.secret_data
  secret_string_wo_version = 1
}

# ---------- Lambda processor ----------
data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  name               = "${local.lambda_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "lambda_logs" {
  role       = aws_iam_role.lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

data "aws_iam_policy_document" "lambda_access" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/uploads/*"]
  }
  statement {
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/thumbs/*"]
  }
  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.callback_hmac.arn]
  }
}

resource "aws_iam_role_policy" "lambda_access" {
  name   = "processor-access"
  role   = aws_iam_role.lambda.id
  policy = data.aws_iam_policy_document.lambda_access.json
}

resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${local.lambda_name}"
  retention_in_days = 7
}

data "archive_file" "processor" {
  type        = "zip"
  source_dir  = "${path.module}/../../functions/processor/build"
  output_path = "${path.module}/.build/processor.zip"
}

resource "aws_lambda_function" "processor" {
  function_name    = local.lambda_name
  role             = aws_iam_role.lambda.arn
  runtime          = "python3.12"
  handler          = "handler.handler"
  filename         = data.archive_file.processor.output_path
  source_code_hash = data.archive_file.processor.output_base64sha256
  memory_size      = 512
  timeout          = 30

  environment {
    variables = {
      CALLBACK_URL   = local.callback_url
      HMAC_SECRET_ID = aws_secretsmanager_secret.callback_hmac.arn
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.lambda,
    aws_iam_role_policy_attachment.lambda_logs,
  ]
}

resource "aws_lambda_permission" "s3_invoke" {
  statement_id  = "AllowS3Invoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.processor.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.uploads.arn
}

resource "aws_s3_bucket_notification" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  lambda_function {
    lambda_function_arn = aws_lambda_function.processor.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "uploads/" # thumbs/ never re-triggers the function
  }
  depends_on = [aws_lambda_permission.s3_invoke]
}

# ---------- Keyless access for Cloud Run (GCP -> AWS federation) ----------
data "aws_iam_policy_document" "gcp_api_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = ["accounts.google.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "accounts.google.com:aud"
      values   = [data.google_service_account.api.unique_id]
    }
    condition {
      test     = "StringEquals"
      variable = "accounts.google.com:sub"
      values   = [data.google_service_account.api.unique_id]
    }
  }
}

resource "aws_iam_role" "gcp_api" {
  name               = "notkutusu-gcp-api"
  assume_role_policy = data.aws_iam_policy_document.gcp_api_trust.json
}

data "aws_iam_policy_document" "gcp_api_access" {
  statement {
    actions = ["s3:PutObject", "s3:GetObject", "s3:DeleteObject"]
    resources = [
      "${aws_s3_bucket.uploads.arn}/uploads/*",
      "${aws_s3_bucket.uploads.arn}/thumbs/*",
    ]
  }
}

resource "aws_iam_role_policy" "gcp_api_access" {
  name   = "uploads-access"
  role   = aws_iam_role.gcp_api.id
  policy = data.aws_iam_policy_document.gcp_api_access.json
}