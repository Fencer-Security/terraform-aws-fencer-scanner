locals {
  # By default the read-only permission set Fencer's configuration scanning requires, generated from
  # Fencer's single source of truth (do not edit policy.json by hand). Supply override_policy_json to
  # replace it wholesale with a policy document you control.
  scanner_policy = var.override_policy_json != null ? var.override_policy_json : file("${path.module}/policy.json")

  # The content reads (Lambda code and layers, container image layers, CloudWatch log events) live in their own
  # policy so an account can opt out of secret and vulnerability scanning of stored content. Generated from
  # Fencer's single source of truth (do not edit content_policy.json by hand).
  content_policy = file("${path.module}/content_policy.json")

  managed_policy_arns = [
    "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess",
    "arn:aws:iam::aws:policy/AWSSecurityHubReadOnlyAccess",
    "arn:aws:iam::aws:policy/SecurityAudit",
  ]

  eks_cluster_names = var.enable_eks_container_scanning ? toset(var.eks_cluster_names) : toset([])
}

resource "aws_iam_policy" "additional_view" {
  name        = var.policy_name
  path        = var.role_path
  description = "Additional read-only permissions Fencer's configuration scanning requires."
  policy      = local.scanner_policy
  tags        = var.tags
}

resource "aws_iam_policy" "content_scan" {
  count = var.enable_content_scanning ? 1 : 0

  name        = var.content_policy_name
  path        = var.role_path
  description = "Lets Fencer read stored content (Lambda code and layers, container image layers, CloudWatch log events) for secret and vulnerability scanning."
  policy      = local.content_policy
  tags        = var.tags
}

data "aws_iam_policy_document" "assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [var.fencer_scanner_principal_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.external_id]
    }
  }
}

resource "aws_iam_role" "fencer_scanner" {
  name               = var.role_name
  path               = var.role_path
  description        = var.role_description
  assume_role_policy = data.aws_iam_policy_document.assume_role.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "additional_view" {
  role       = aws_iam_role.fencer_scanner.name
  policy_arn = aws_iam_policy.additional_view.arn
}

resource "aws_iam_role_policy_attachment" "content_scan" {
  count = var.enable_content_scanning ? 1 : 0

  role       = aws_iam_role.fencer_scanner.name
  policy_arn = aws_iam_policy.content_scan[0].arn
}

resource "aws_iam_role_policy_attachment" "managed" {
  for_each   = toset(local.managed_policy_arns)
  role       = aws_iam_role.fencer_scanner.name
  policy_arn = each.value
}

resource "aws_eks_access_entry" "fencer_scanner" {
  for_each      = local.eks_cluster_names
  cluster_name  = each.value
  principal_arn = aws_iam_role.fencer_scanner.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "fencer_scanner" {
  for_each      = local.eks_cluster_names
  cluster_name  = each.value
  principal_arn = aws_iam_role.fencer_scanner.arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.fencer_scanner]
}
