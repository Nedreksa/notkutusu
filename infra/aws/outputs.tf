output "uploads_bucket" {
  value = aws_s3_bucket.uploads.bucket
}

output "gcp_api_role_arn" {
  value = aws_iam_role.gcp_api.arn
}

output "lambda_name" {
  value = aws_lambda_function.processor.function_name
}

output "callback_url" {
  value = local.callback_url
}