terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

variable "endpoint" {
  type        = string
  description = "URL of the AWS emulator the real provider talks to."
}

variable "content_scanning" {
  type    = bool
  default = true
}

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true

  endpoints {
    iam = var.endpoint
    sts = var.endpoint
  }
}

module "fencer_scanner" {
  source = "../../.."

  fencer_scanner_principal_arn = "arn:aws:iam::000000000000:role/fencer-scanner"
  external_id                  = "integration-external-id"
  enable_content_scanning      = var.content_scanning
}

output "role_arn" {
  value = module.fencer_scanner.role_arn
}
