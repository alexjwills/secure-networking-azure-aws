terraform {
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "5.100.0"
    }
  }

  backend "s3" {
    bucket       = "ajw-tfstate-secure-networking"
    key          = "b-aws.tfstate"
    region       = "eu-west-2"
    profile      = "portfolio"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region  = "eu-west-2"
  profile = "portfolio"

  default_tags {
    tags = {
      project    = "secure-networking"
      managed_by = "terraform"
    }
  }
}