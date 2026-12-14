terraform {
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "5.100.0"
    }
  }
  # No backend block: this folder keeps local state, because it creates the backend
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