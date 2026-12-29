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

variable "resource_map_object_arns" {
  type        = list(string)
  description = "ARNs of the S3 objects that hold your Fencer resource maps. When set, the module adds a policy that grants s3:GetObject on these objects only. Leave empty to grant no object reads."
  default     = []

  validation {
    condition     = alltrue([for arn in var.resource_map_object_arns : can(regex("^arn:aws[a-z-]*:s3:::[^/]+/.+$", arn))])
    error_message = "Each resource_map_object_arns entry must be an S3 object ARN, such as arn:aws:s3:::my-bucket/fencer/resource-map.json."
  }
}

variable "resource_map_kms_key_arns" {
  type        = list(string)
  description = "ARNs of the KMS keys that encrypt the resource map objects. When set, the module adds kms:Decrypt on these keys only. Leave empty if the objects use S3-managed keys."
  default     = []

  validation {
    condition     = alltrue([for arn in var.resource_map_kms_key_arns : can(regex("^arn:aws[a-z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/.+$", arn))])
    error_message = "Each resource_map_kms_key_arns entry must be a KMS key ARN (arn:aws:kms:<region>:<account>:key/<id>). Alias ARNs do not work for kms:Decrypt."
  }
}

variable "resource_map_policy_name" {
  type        = string
  description = "Name of the customer-managed policy holding the resource map reads. Only created when resource_map_object_arns or resource_map_kms_key_arns is set."
  default     = "FencerResourceMapReadPrivileges"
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
