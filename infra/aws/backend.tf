    terraform {
  backend "s3" {
    bucket       = "notkutusu-tfstate-046532213607"
    key          = "aws/terraform.tfstate"
    region       = "eu-north-1"
    use_lockfile = true
    encrypt      = true
  }
}