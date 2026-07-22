output "role_arn" {
  description = "ARN of the created IAM role. Paste this into the AWS connection form in Fencer."
  value       = aws_iam_role.fencer_scanner.arn
}

output "role_name" {
  description = "Name of the created IAM role."
  value       = aws_iam_role.fencer_scanner.name
}

output "external_id" {
  description = "The external ID configured on the role's trust policy (echoed back for convenience)."
  value       = var.external_id
}
