terraform {
  required_version = "~> 1.17.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
  }

  backend "azurerm" {
    resource_group_name  = "rg-tfstate-tf"
    storage_account_name = "sttfstateajwtf"
    container_name       = "tfstate"
    key                  = "b-network.tfstate"
    use_azuread_auth     = true
  }
}

provider "azurerm" {
  features {}
  subscription_id     = var.subscription_id
  storage_use_azuread = true
}

variable "subscription_id" {
  type        = string
  description = "Azure Subscription ID"
}

variable "compute_enabled" {
  description = "Build the test VM and Bastion. Off between test sessions to avoid hourly charges."
  type        = bool
  default     = false
}

variable "firewall_enabled" {
  description = "Build Azure Firewall, its policy and the spoke route tables. Off between test sessions because it bills by the hour."
  type        = bool
  default     = false
}

variable "web_enabled" {
  description = "Build the load-balanced web VMs. Off between test sessions to avoid hourly charges."
  type        = bool
  default     = false
}

variable "my_ip" {
  description = "Public IP allowed to reach the web tier, in CIDR form (x.x.x.x/32). Set with TF_VAR_my_ip."
  type        = string
  default     = null
  sensitive   = true
}