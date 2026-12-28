terraform {
  required_version = ">= 1.6, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.75.0"
    }
  }
}

variable "personal_account_id" {
  type        = string
  description = "Verified personal AWS account ID. Set only in the ignored terraform.tfvars."
  sensitive   = true
  validation {
    condition     = can(regex("^[0-9]{12}$", var.personal_account_id))
    error_message = "Provide the verified 12-digit personal account ID."
  }
}

variable "operator_cidr" {
  type        = string
  description = "Single public IPv4 address for kubectl access."
  validation {
    condition     = can(cidrnetmask(var.operator_cidr)) && endswith(var.operator_cidr, "/32")
    error_message = "Only a single IPv4 /32 is permitted."
  }
}

provider "aws" {
  profile             = "personal"
  region              = "ap-northeast-2"
  allowed_account_ids = [var.personal_account_id]

  default_tags {
    tags = {
      Project   = local.name
      ManagedBy = "Terraform"
      Purpose   = "personal-lab"
    }
  }
}
