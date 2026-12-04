terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

module "fencer_scanner" {
  source = "../../"

  # Copy both values from the AWS connection instructions in the Fencer app.
  fencer_scanner_principal_arn = "arn:aws:iam::000000000000:role/fencer-scanner"
  external_id                  = "replace-with-external-id-from-fencer"

  # Leave out the content policy: Fencer cannot read Lambda code, container image layers or log events.
  # Mark the connection configuration-only in Fencer as well.
  enable_content_scanning = false
}

output "fencer_role_arn" {
  description = "Paste this ARN into the AWS connection form in Fencer."
  value       = module.fencer_scanner.role_arn
}
