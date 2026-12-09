terraform {
  backend "gcs" {
    bucket = "notkutusu-tfstate-476163266747"
    prefix = "bootstrap/gcp"
  }
}