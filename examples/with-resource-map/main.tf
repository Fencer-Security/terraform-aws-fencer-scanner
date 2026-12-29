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

  # Let Fencer read your resource map objects, and only those objects.
  resource_map_object_arns = ["arn:aws:s3:::my-terraform-artifacts/fencer/resource-map.json"]

  # Only needed when the objects use SSE-KMS. Use key ARNs, not alias ARNs.
  resource_map_kms_key_arns = ["arn:aws:kms:us-east-1:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"]
}

output "fencer_role_arn" {
  description = "Paste this ARN into the AWS connection form in Fencer."
  value       = module.fencer_scanner.role_arn
}
