variable "region" {
  type    = string
  default = "eu-north-1"
}

variable "gcp_project" {
  type    = string
  default = "notkutusu"
}

variable "gcp_region" {
  type    = string
  default = "europe-west1"
}

variable "allowed_origins" {
  type = list(string)
  default = [
    "http://localhost:5173",
    "https://notkutusu.web.app",
    "https://notkutusu.firebaseapp.com",
  ]
}