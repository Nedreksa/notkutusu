output "state_bucket" {
  value = aws_s3_bucket.tfstate.bucket
}

output "gh_plan_role_arn" {
  value = aws_iam_role.gh_plan.arn
}

output "gh_deploy_role_arn" {
  value = aws_iam_role.gh_deploy.arn
}