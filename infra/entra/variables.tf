variable "tenant_id" {
  type    = string
  default = "ea8a03d3-b386-4627-bf0d-cf891bdf55c0"
}

variable "spa_redirect_uris" {
  type = list(string)
  default = [
    "http://localhost:5173/",
    "https://notkutusu.web.app/",
    "https://notkutusu.firebaseapp.com/",
  ]
}