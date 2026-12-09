output "tenant_id" {
  value = var.tenant_id
}

output "api_client_id" {
  value = azuread_application.api.client_id
}

output "api_scope" {
  value = "api://${azuread_application.api.client_id}/access_as_user"
}

output "web_client_id" {
  value = azuread_application.web.client_id
}