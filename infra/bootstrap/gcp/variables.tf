variable "project_id" {
  type    = string
  default = "notkutusu"
}

variable "region" {
  type    = string
  default = "europe-west1"
}

variable "github_repo" {
  type    = string
  default = "Nedreksa/notkutusu"
}

variable "github_sub_prefix" {
  type        = string
  description = "GitHub OIDC immutable subject prefix (owner@id/repo@id)"
  default     = "repo:Nedreksa@117173868/notkutusu@1490287319"
}