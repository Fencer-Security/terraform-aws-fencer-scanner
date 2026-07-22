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

  fencer_scanner_principal_arn = "arn:aws:iam::000000000000:role/fencer-scanner"
  external_id                  = "replace-with-external-id-from-fencer"

  # Grant Kubernetes read access so Fencer can scan containers in these EKS clusters.
  enable_eks_container_scanning = true
  eks_cluster_names             = ["production-cluster", "staging-cluster"]

  tags = {
    ManagedBy = "terraform"
    Purpose   = "fencer-scanning"
  }
}

output "fencer_role_arn" {
  description = "Paste this ARN into the AWS connection form in Fencer."
  value       = module.fencer_scanner.role_arn
}
