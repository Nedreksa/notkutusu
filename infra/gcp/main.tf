terraform {
  required_version = ">= 1.10"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
     random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
google-beta = {
      source  = "hashicorp/google-beta"
      version = "~> 7.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
provider "google-beta" {
  project = var.project_id
  region  = var.region
}

# ---------- API'ler ----------
locals {
  apis = [
    "firestore.googleapis.com",
    "run.googleapis.com",
    "artifactregistry.googleapis.com",
    "secretmanager.googleapis.com",
    "firebase.googleapis.com",
    "firebasehosting.googleapis.com",
  ]
}

resource "google_project_service" "apis" {
  for_each           = toset(local.apis)
  service            = each.value
  disable_on_destroy = false
}

# ---------- Firestore ----------
resource "google_firestore_database" "default" {
  name                    = "(default)"
  location_id             = var.region
  type                    = "FIRESTORE_NATIVE"
  delete_protection_state = "DELETE_PROTECTION_DISABLED"
  deletion_policy         = "DELETE"

  depends_on = [google_project_service.apis]
}

# ---------- Artifact Registry ----------
resource "google_artifact_registry_repository" "api" {
  repository_id = "notkutusu"
  location      = var.region
  format        = "DOCKER"
  description   = "NotKutusu container images"

  cleanup_policy_dry_run = false

  cleanup_policies {
    id     = "keep-latest-3"
    action = "KEEP"
    most_recent_versions {
      keep_count = 3
    }
  }

  cleanup_policies {
    id     = "delete-older-than-1d"
    action = "DELETE"
    condition {
      tag_state  = "ANY"
      older_than = "86400s"
    }
  }

  depends_on = [google_project_service.apis]
}

# ---------- API runtime kimliği ----------
resource "google_service_account" "api" {
  account_id   = "api-runtime"
  display_name = "NotKutusu API (Cloud Run runtime)"
}

resource "google_project_iam_member" "api_firestore" {
  project = var.project_id
  role    = "roles/datastore.user"
  member  = "serviceAccount:${google_service_account.api.email}"
}

# ---------- Cloud Run ----------
resource "google_cloud_run_v2_service" "api" {
  name                 = "notkutusu-api"
  location             = var.region
  ingress              = "INGRESS_TRAFFIC_ALL"
  deletion_protection  = false
  invoker_iam_disabled = true # kimlik doğrulama uygulamada (Entra JWT)

  template {
    service_account = google_service_account.api.email

    scaling {
      min_instance_count = 0
      max_instance_count = 2
    }

    containers {
      image = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.api.repository_id}/api:${var.api_image_tag}"

      ports {
        container_port = 8080
      }

      resources {
        limits = {
          cpu    = "1"
          memory = "512Mi"
        }
        cpu_idle = true
      }

      env {
        name  = "GOOGLE_CLOUD_PROJECT"
        value = var.project_id
      }
      env {
        name  = "ENTRA_TENANT_ID"
        value = var.entra_tenant_id
      }
      env {
        name  = "ENTRA_API_CLIENT_ID"
        value = var.entra_api_client_id
      }
      env {
        name  = "ALLOWED_ORIGINS"
        value = var.allowed_origins
      }
            env {
        name  = "AWS_REGION"
        value = var.aws_region
      }
      env {
        name  = "UPLOADS_BUCKET"
        value = "notkutusu-uploads-${var.aws_account_id}"
      }
      env {
        name  = "AWS_ROLE_ARN"
        value = "arn:aws:iam::${var.aws_account_id}:role/notkutusu-gcp-api"
      }
      env {
        name = "CALLBACK_HMAC"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.callback_hmac.secret_id
            version = "latest"
          }
        }
      }
    }
  }

  depends_on = [
    google_project_service.apis,
    google_project_iam_member.api_firestore,
    google_secret_manager_secret_iam_member.api_callback_hmac,
  ]
  
}

# ---------- Callback HMAC secret (shared with AWS Lambda) ----------
# Generated ephemerally and written with a write-only attribute:
# the secret value is never stored in Terraform state.
ephemeral "random_password" "callback_hmac" {
  length  = 48
  special = false
}

resource "google_secret_manager_secret" "callback_hmac" {
  secret_id = "callback-hmac"

  replication {
    auto {}
  }

  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_version" "callback_hmac" {
  secret                 = google_secret_manager_secret.callback_hmac.id
  secret_data_wo         = ephemeral.random_password.callback_hmac.result
  secret_data_wo_version = 1 # bump to rotate the secret
}

resource "google_secret_manager_secret_iam_member" "api_callback_hmac" {
  secret_id = google_secret_manager_secret.callback_hmac.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.api.email}"
}

# ---------- Firebase Hosting (front end) ----------
resource "google_firebase_project" "default" {
  provider   = google-beta
  project    = var.project_id
  depends_on = [google_project_service.apis]
}

resource "google_firebase_hosting_site" "web" {
  provider   = google-beta
  project    = var.project_id
  site_id    = var.project_id
  depends_on = [google_firebase_project.default]
}