terraform {
  backend "s3" {
    bucket       = "notkutusu-tfstate-046532213607"
    key          = "bootstrap/aws.tfstate"
    region       = "eu-north-1"
    use_lockfile = true
    encrypt      = true
  }
}