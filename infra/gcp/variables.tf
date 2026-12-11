variable "project_id" {
  type    = string
  default = "notkutusu"
}

variable "region" {
  type    = string
  default = "europe-west1"
}

variable "api_image_tag" {
  type        = string
  description = "Artifact Registry'deki api image tag'i (git short sha)"
}

variable "entra_tenant_id" {
  type    = string
  default = "ea8a03d3-b386-4627-bf0d-cf891bdf55c0"
}

variable "entra_api_client_id" {
  type    = string
  default = "c0c6e27f-1496-4f2a-b3cf-6b0bb0349b92"
}

variable "allowed_origins" {
  type    = string
  default = "http://localhost:5173,https://notkutusu.web.app,https://notkutusu.firebaseapp.com"
}

variable "aws_account_id" {
  type    = string
  default = "046532213607"
}

variable "aws_region" {
  type    = string
  default = "eu-north-1"
}

variable "github_sub_prefix" {
  type        = string
  description = "GitHub OIDC immutable subject prefix (owner@id/repo@id)"
  default     = "repo:Nedreksa@117173868/notkutusu@1490287319"
}