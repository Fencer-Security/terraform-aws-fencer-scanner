mock_provider "aws" {
  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::123456789012:policy/mock"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/mock"
    }
  }

  # The provider renders this document client-side, which a mock does not do. The trust policy's rendered
  # content is checked against a real provider in tests/integration; here the document's arguments are asserted.
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

variables {
  fencer_scanner_principal_arn = "arn:aws:iam::000000000000:role/fencer-scanner"
  external_id                  = "test-external-id"
}

run "defaults_attach_both_customer_policies_and_the_managed_ones" {
  command = apply

  assert {
    condition     = aws_iam_role.fencer_scanner.name == "FencerScannerRole"
    error_message = "The role defaults to FencerScannerRole."
  }

  assert {
    condition     = aws_iam_policy.additional_view.name == "FencerAdditionalViewPrivileges"
    error_message = "The configuration policy defaults to FencerAdditionalViewPrivileges."
  }

  assert {
    condition     = length(aws_iam_policy.content_scan) == 1 && aws_iam_policy.content_scan[0].name == "FencerContentScanPrivileges"
    error_message = "The content policy is created by default as FencerContentScanPrivileges."
  }

  assert {
    condition     = aws_iam_policy.additional_view.policy == file("${path.module}/policy.json")
    error_message = "The configuration policy is policy.json."
  }

  assert {
    condition     = aws_iam_policy.content_scan[0].policy == file("${path.module}/content_policy.json")
    error_message = "The content policy is content_policy.json."
  }

  assert {
    condition = toset(keys(aws_iam_role_policy_attachment.managed)) == toset([
      "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess",
      "arn:aws:iam::aws:policy/AWSSecurityHubReadOnlyAccess",
      "arn:aws:iam::aws:policy/SecurityAudit",
    ])
    error_message = "The three AWS-managed policies are attached."
  }

  assert {
    condition     = aws_iam_role_policy_attachment.additional_view.policy_arn == aws_iam_policy.additional_view.arn
    error_message = "The configuration policy is attached to the role."
  }

  assert {
    condition     = aws_iam_role_policy_attachment.content_scan[0].policy_arn == aws_iam_policy.content_scan[0].arn
    error_message = "The content policy is attached to the role."
  }

  assert {
    condition     = length(aws_eks_access_entry.fencer_scanner) == 0 && length(aws_eks_access_policy_association.fencer_scanner) == 0
    error_message = "No EKS access is granted by default."
  }
}

run "trust_policy_allows_only_the_fencer_principal_with_the_external_id" {
  command = plan

  assert {
    condition     = data.aws_iam_policy_document.assume_role.statement[0].effect == "Allow"
    error_message = "The trust statement allows."
  }

  assert {
    condition     = toset(data.aws_iam_policy_document.assume_role.statement[0].actions) == toset(["sts:AssumeRole"])
    error_message = "The trust statement allows only sts:AssumeRole."
  }

  assert {
    condition     = length(data.aws_iam_policy_document.assume_role.statement) == 1
    error_message = "There is exactly one trust statement."
  }

  assert {
    condition = (
      length(data.aws_iam_policy_document.assume_role.statement[0].principals) == 1 &&
      toset([for principal in data.aws_iam_policy_document.assume_role.statement[0].principals : principal.type]) == toset(["AWS"]) &&
      toset(flatten([for principal in data.aws_iam_policy_document.assume_role.statement[0].principals : tolist(principal.identifiers)])) == toset(["arn:aws:iam::000000000000:role/fencer-scanner"])
    )
    error_message = "Only the Fencer scanner principal can assume the role."
  }

  assert {
    condition = (
      length(data.aws_iam_policy_document.assume_role.statement[0].condition) == 1 &&
      toset([for c in data.aws_iam_policy_document.assume_role.statement[0].condition : c.test]) == toset(["StringEquals"]) &&
      toset([for c in data.aws_iam_policy_document.assume_role.statement[0].condition : c.variable]) == toset(["sts:ExternalId"]) &&
      toset(flatten([for c in data.aws_iam_policy_document.assume_role.statement[0].condition : tolist(c.values)])) == toset(["test-external-id"])
    )
    error_message = "Assuming the role requires the external ID."
  }
}

run "content_scanning_off_leaves_out_the_content_policy" {
  command = apply

  variables {
    enable_content_scanning = false
  }

  assert {
    condition     = length(aws_iam_policy.content_scan) == 0
    error_message = "The content policy is not created."
  }

  assert {
    condition     = length(aws_iam_role_policy_attachment.content_scan) == 0
    error_message = "The content policy is not attached."
  }

  assert {
    condition     = aws_iam_policy.additional_view.policy == file("${path.module}/policy.json")
    error_message = "The configuration policy is still policy.json."
  }

  assert {
    condition     = length(aws_iam_role_policy_attachment.managed) == 3
    error_message = "The managed policies are still attached."
  }
}

run "names_path_and_tags_pass_through" {
  command = apply

  variables {
    role_name           = "CustomScanner"
    policy_name         = "CustomView"
    content_policy_name = "CustomContent"
    role_path           = "/fencer/"
    role_description    = "custom description"
    tags                = { team = "security" }
  }

  assert {
    condition     = aws_iam_role.fencer_scanner.name == "CustomScanner" && aws_iam_role.fencer_scanner.path == "/fencer/" && aws_iam_role.fencer_scanner.description == "custom description"
    error_message = "The role takes its name, path and description from the variables."
  }

  assert {
    condition     = aws_iam_policy.additional_view.name == "CustomView" && aws_iam_policy.additional_view.path == "/fencer/"
    error_message = "The configuration policy takes its name and path from the variables."
  }

  assert {
    condition     = aws_iam_policy.content_scan[0].name == "CustomContent" && aws_iam_policy.content_scan[0].path == "/fencer/"
    error_message = "The content policy takes its name and path from the variables."
  }

  assert {
    condition = (
      aws_iam_role.fencer_scanner.tags == tomap({ team = "security" }) &&
      aws_iam_policy.additional_view.tags == tomap({ team = "security" }) &&
      aws_iam_policy.content_scan[0].tags == tomap({ team = "security" })
    )
    error_message = "Tags reach the role and both policies."
  }
}

run "override_replaces_the_configuration_policy_only" {
  command = apply

  variables {
    override_policy_json = "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":\"ec2:DescribeInstances\",\"Resource\":\"*\"}]}"
  }

  assert {
    condition     = aws_iam_policy.additional_view.policy == var.override_policy_json
    error_message = "The override replaces the configuration policy."
  }

  assert {
    condition     = aws_iam_policy.content_scan[0].policy == file("${path.module}/content_policy.json")
    error_message = "The override does not touch the content policy."
  }

  assert {
    condition     = length(aws_iam_role_policy_attachment.managed) == 3
    error_message = "The override does not remove the managed policies."
  }
}

run "eks_access_is_granted_per_cluster_when_enabled" {
  command = apply

  variables {
    enable_eks_container_scanning = true
    eks_cluster_names             = ["prod", "staging"]
  }

  assert {
    condition     = toset(keys(aws_eks_access_entry.fencer_scanner)) == toset(["prod", "staging"])
    error_message = "Each listed cluster gets an access entry."
  }

  assert {
    condition     = toset(keys(aws_eks_access_policy_association.fencer_scanner)) == toset(["prod", "staging"])
    error_message = "Each listed cluster gets a policy association."
  }

  assert {
    condition = alltrue([
      for association in aws_eks_access_policy_association.fencer_scanner :
      association.policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy" &&
      one(association.access_scope).type == "cluster"
    ])
    error_message = "Access is the view policy at cluster scope."
  }

  assert {
    condition     = alltrue([for entry in aws_eks_access_entry.fencer_scanner : entry.type == "STANDARD"])
    error_message = "Access entries are STANDARD."
  }
}

run "eks_cluster_names_are_ignored_while_disabled" {
  command = apply

  variables {
    enable_eks_container_scanning = false
    eks_cluster_names             = ["prod"]
  }

  assert {
    condition     = length(aws_eks_access_entry.fencer_scanner) == 0 && length(aws_eks_access_policy_association.fencer_scanner) == 0
    error_message = "Listed clusters get no access while EKS scanning is disabled."
  }
}

run "empty_resource_map_inputs_add_no_policy" {
  command = apply

  assert {
    condition     = length(aws_iam_policy.resource_map_read) == 0 && length(aws_iam_role_policy_attachment.resource_map_read) == 0
    error_message = "No resource map policy is created or attached while both inputs are empty."
  }

  assert {
    condition     = aws_iam_policy.additional_view.policy == file("${path.module}/policy.json")
    error_message = "The configuration policy is still policy.json."
  }
}

run "resource_map_inputs_scope_the_policy_exactly" {
  command = apply

  variables {
    resource_map_object_arns  = ["arn:aws:s3:::customer-maps/fencer/resource-map.json"]
    resource_map_kms_key_arns = ["arn:aws:kms:us-east-1:123456789012:key/1234abcd-12ab-34cd-56ef-1234567890ab"]
    tags                      = { team = "security" }
  }

  assert {
    condition = jsondecode(aws_iam_policy.resource_map_read[0].policy) == {
      Version = "2012-10-17"
      Statement = [
        {
          Sid      = "ReadResourceMapObjects"
          Effect   = "Allow"
          Action   = ["s3:GetObject"]
          Resource = ["arn:aws:s3:::customer-maps/fencer/resource-map.json"]
        },
        {
          Sid      = "DecryptResourceMapObjects"
          Effect   = "Allow"
          Action   = ["kms:Decrypt"]
          Resource = ["arn:aws:kms:us-east-1:123456789012:key/1234abcd-12ab-34cd-56ef-1234567890ab"]
        },
      ]
    }
    error_message = "The resource map policy grants s3:GetObject on the listed objects and kms:Decrypt on the listed keys, and nothing else."
  }

  assert {
    condition = (
      aws_iam_policy.resource_map_read[0].name == "FencerResourceMapReadPrivileges" &&
      aws_iam_policy.resource_map_read[0].path == "/" &&
      aws_iam_policy.resource_map_read[0].tags == tomap({ team = "security" })
    )
    error_message = "The resource map policy follows the module's naming, path and tagging."
  }

  assert {
    condition     = aws_iam_role_policy_attachment.resource_map_read[0].policy_arn == aws_iam_policy.resource_map_read[0].arn
    error_message = "The resource map policy is attached to the role."
  }

  assert {
    condition     = aws_iam_policy.additional_view.policy == file("${path.module}/policy.json")
    error_message = "The resource map inputs do not change the configuration policy."
  }
}

run "resource_map_kms_keys_alone_grant_decrypt_only" {
  command = apply

  variables {
    resource_map_kms_key_arns = ["arn:aws:kms:us-east-1:123456789012:key/1234abcd-12ab-34cd-56ef-1234567890ab"]
  }

  assert {
    condition = (
      length(jsondecode(aws_iam_policy.resource_map_read[0].policy).Statement) == 1 &&
      jsondecode(aws_iam_policy.resource_map_read[0].policy).Statement[0].Action == ["kms:Decrypt"]
    )
    error_message = "With only KMS keys set, the policy holds the decrypt statement and no object read."
  }
}

run "a_resource_map_bucket_arn_is_rejected" {
  command = plan

  variables {
    resource_map_object_arns = ["arn:aws:s3:::customer-maps"]
  }

  expect_failures = [var.resource_map_object_arns]
}

run "a_resource_map_kms_alias_arn_is_rejected" {
  command = plan

  variables {
    resource_map_kms_key_arns = ["arn:aws:kms:us-east-1:123456789012:alias/fencer"]
  }

  expect_failures = [var.resource_map_kms_key_arns]
}

run "an_invalid_principal_arn_is_rejected" {
  command = plan

  variables {
    fencer_scanner_principal_arn = "not-an-arn"
  }

  expect_failures = [var.fencer_scanner_principal_arn]
}

run "an_empty_external_id_is_rejected" {
  command = plan

  variables {
    external_id = ""
  }

  expect_failures = [var.external_id]
}

run "an_override_that_is_not_json_is_rejected" {
  command = plan

  variables {
    override_policy_json = "not json"
  }

  expect_failures = [var.override_policy_json]
}
