terraform {
  required_version = ">= 1.10"
  required_providers {
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azuread" {
  tenant_id = var.tenant_id
}

data "azuread_client_config" "current" {}

locals {
  graph_app_id   = "00000003-0000-0000-c000-000000000000" # Microsoft Graph
  graph_userread = "e1fe6dd8-ba31-4d61-89e7-88639da4683d" # User.Read
}

resource "random_uuid" "scope_id" {}

# ---------- API (backend) ----------
resource "azuread_application" "api" {
  display_name     = "notkutusu-api"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]

  api {
    requested_access_token_version = 2

    oauth2_permission_scope {
      id                         = random_uuid.scope_id.result
      value                      = "access_as_user"
      type                       = "User"
      enabled                    = true
      admin_consent_display_name = "Access NotKutusu API"
      admin_consent_description  = "Allows the app to call the NotKutusu API as the signed-in user."
      user_consent_display_name  = "Access NotKutusu API"
      user_consent_description   = "Allows the app to call the NotKutusu API on your behalf."
    }
  }

  lifecycle {
    ignore_changes = [identifier_uris]
  }
}

resource "azuread_application_identifier_uri" "api" {
  application_id = azuread_application.api.id
  identifier_uri = "api://${azuread_application.api.client_id}"
}

resource "azuread_service_principal" "api" {
  client_id = azuread_application.api.client_id
  owners    = [data.azuread_client_config.current.object_id]
}

# ---------- Web (SPA) ----------
resource "azuread_application" "web" {
  display_name     = "notkutusu-web"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]

  single_page_application {
    redirect_uris = var.spa_redirect_uris
  }

  required_resource_access {
    resource_app_id = azuread_application.api.client_id
    resource_access {
      id   = random_uuid.scope_id.result
      type = "Scope"
    }
  }

  required_resource_access {
    resource_app_id = local.graph_app_id
    resource_access {
      id   = local.graph_userread
      type = "Scope"
    }
  }
}

resource "azuread_service_principal" "web" {
  client_id = azuread_application.web.client_id
  owners    = [data.azuread_client_config.current.object_id]
}

# ---------- Admin consent (kullanıcıya onay ekranı çıkmasın) ----------
data "azuread_service_principal" "graph" {
  client_id = local.graph_app_id
}

resource "azuread_service_principal_delegated_permission_grant" "web_to_api" {
  service_principal_object_id          = azuread_service_principal.web.object_id
  resource_service_principal_object_id = azuread_service_principal.api.object_id
  claim_values                         = ["access_as_user"]
}

resource "azuread_service_principal_delegated_permission_grant" "web_to_graph" {
  service_principal_object_id          = azuread_service_principal.web.object_id
  resource_service_principal_object_id = data.azuread_service_principal.graph.object_id
  claim_values                         = ["openid", "profile", "User.Read"]
}

# Geliştirme: Azure CLI'ın API için token alabilmesi
resource "azuread_application_pre_authorized" "azure_cli_dev" {
  application_id       = azuread_application.api.id
  authorized_client_id = "04b07795-8ddb-461a-bbee-02f9e1bf7b46" # Microsoft Azure CLI
  permission_ids       = [random_uuid.scope_id.result]
}