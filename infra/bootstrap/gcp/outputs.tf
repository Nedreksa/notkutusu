output "state_bucket" {
  value = google_storage_bucket.tfstate.name
}

output "wif_provider" {
  value = google_iam_workload_identity_pool_provider.github.name
}

output "gh_plan_sa" {
  value = google_service_account.gh_plan.email
}

output "gh_deploy_sa" {
  value = google_service_account.gh_deploy.email
}