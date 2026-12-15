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

variable "compute_enabled" {
  description = "Build the SSM endpoints and test instance. Off between test sessions because endpoints bill hourly."
  type        = bool
  default     = false
}

variable "nat_enabled" {
  description = "Build a NAT gateway for outbound internet from the private subnets. Off by default: billed hourly and per GB."
  type        = bool
  default     = false
}

variable "web_enabled" {
  description = "Build the ALB and Auto Scaling web tier (billed hourly)"
  type        = bool
  default     = false
}

variable "my_ip" {
  description = "My home public IP in CIDR form, set with TF_VAR_my_ip"
  type        = string
  default     = null
  sensitive   = true
}