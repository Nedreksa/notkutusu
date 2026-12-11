terraform {
  required_version = ">= 1.10"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

data "google_project" "this" {}

# ---------- Gerekli API'ler ----------
locals {
  apis = [
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "sts.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "storage.googleapis.com",
  ]
}

resource "google_project_service" "apis" {
  for_each           = toset(local.apis)
  service            = each.value
  disable_on_destroy = false
}

# ---------- Terraform state bucket ----------
resource "google_storage_bucket" "tfstate" {
  name                        = "${var.project_id}-tfstate-${data.google_project.this.number}"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      num_newer_versions = 10
    }
    action {
      type = "Delete"
    }
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.apis]
}

# ---------- GitHub Workload Identity Federation ----------
resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github-pool"
  display_name              = "GitHub Actions"
  depends_on                = [google_project_service.apis]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-provider"
  display_name                       = "GitHub OIDC"

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }

  attribute_condition = "assertion.repository == '${var.github_repo}'"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

locals {
  pool_principal = "principal://iam.googleapis.com/projects/${data.google_project.this.number}/locations/global/workloadIdentityPools/${google_iam_workload_identity_pool.github.workload_identity_pool_id}/subject"
}

# ---------- Service account'lar ----------
resource "google_service_account" "gh_plan" {
  account_id   = "gh-plan"
  display_name = "GitHub Actions - terraform plan (PR)"
  depends_on   = [google_project_service.apis]
}

resource "google_service_account" "gh_deploy" {
  account_id   = "gh-deploy"
  display_name = "GitHub Actions - deploy (main)"
  depends_on   = [google_project_service.apis]
}

# Sadece PR'lar gh-plan'ı kullanabilir
resource "google_service_account_iam_member" "gh_plan_wif" {
  service_account_id = google_service_account.gh_plan.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "${local.pool_principal}/${var.github_sub_prefix}:pull_request"
}

# Sadece main branch gh-deploy'u kullanabilir
resource "google_service_account_iam_member" "gh_deploy_wif" {
  service_account_id = google_service_account.gh_deploy.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "${local.pool_principal}/${var.github_sub_prefix}:ref:refs/heads/main"
}

# gh-plan: okuma + state dosyası/kilidi
resource "google_project_iam_member" "gh_plan_roles" {
  for_each = toset([
    "roles/viewer",
    "roles/iam.securityReviewer",
    "roles/secretmanager.secretAccessor",
  ])
  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.gh_plan.email}"
}

resource "google_storage_bucket_iam_member" "gh_plan_state" {
  bucket = google_storage_bucket.tfstate.name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.gh_plan.email}"
}

# gh-deploy: proje sahibi (öğrenci projesi için basit tutuldu)
resource "google_project_iam_member" "gh_deploy_owner" {
  project = var.project_id
  role    = "roles/owner"
  member  = "serviceAccount:${google_service_account.gh_deploy.email}"
}