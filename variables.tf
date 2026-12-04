variable "fencer_scanner_principal_arn" {
  type        = string
  description = "The Fencer principal ARN that is allowed to assume this role. Copy it from the AWS connection instructions in the Fencer app."

  validation {
    condition     = can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:", var.fencer_scanner_principal_arn))
    error_message = "fencer_scanner_principal_arn must be a valid AWS IAM principal ARN."
  }
}

variable "external_id" {
  type        = string
  description = "The STS external ID Fencer generated for this connection. Copy it from the AWS connection instructions in the Fencer app."

  validation {
    condition     = length(var.external_id) > 0
    error_message = "external_id must not be empty."
  }
}

variable "role_name" {
  type        = string
  description = "Name of the IAM role Fencer will assume."
  default     = "FencerScannerRole"
}

variable "policy_name" {
  type        = string
  description = "Name of the customer-managed policy holding Fencer's additional read-only permissions."
  default     = "FencerAdditionalViewPrivileges"
}

variable "role_path" {
  type        = string
  description = "Path for the IAM role and policy."
  default     = "/"
}

variable "role_description" {
  type        = string
  description = "Description applied to the IAM role."
  default     = "Cross-account read-only access for Fencer configuration scanning."
}

variable "override_policy_json" {
  type        = string
  description = "Replace Fencer's default read policy entirely with this IAM policy document (JSON). Leave null to use the default. When set, you own keeping it aligned with what Fencer needs — reducing it may cause scan gaps."
  default     = null

  validation {
    condition     = var.override_policy_json == null || can(jsondecode(var.override_policy_json))
    error_message = "override_policy_json must be a valid JSON IAM policy document."
  }
}

variable "enable_content_scanning" {
  type        = bool
  description = "Attach the content policy so Fencer can read Lambda code and layers, container image layers and CloudWatch log events for secret and vulnerability scanning. Set false to scan configuration only, and mark the connection configuration-only in Fencer."
  default     = true
}

variable "content_policy_name" {
  type        = string
  description = "Name of the customer-managed policy holding Fencer's content reads. Only created when enable_content_scanning is true."
  default     = "FencerContentScanPrivileges"
}

variable "enable_eks_container_scanning" {
  type        = bool
  description = "Grant the scanner role Kubernetes read access (EKS access entries) so Fencer can scan containers running in the listed EKS clusters."
  default     = false
}

variable "eks_cluster_names" {
  type        = list(string)
  description = "Names of the EKS clusters to grant read access to when enable_eks_container_scanning is true."
  default     = []
}

variable "tags" {
  type        = map(string)
  description = "Tags to apply to the created IAM resources."
  default     = {}
}
