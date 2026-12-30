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

# The two policy files are generated from Fencer's source of truth. These tests hold the properties that
# matter to a customer reading them, so a bad regeneration fails here instead of in someone's account.

run "configuration_policy_reads_configuration_only" {
  command = plan

  assert {
    condition     = alltrue([for statement in jsondecode(file("${path.module}/policy.json")).Statement : statement.Effect == "Allow"])
    error_message = "policy.json has an Allow statement only."
  }

  assert {
    condition     = length(jsondecode(file("${path.module}/policy.json")).Statement) == 2
    error_message = "policy.json has the read statement and the API Gateway statement, and nothing else."
  }

  assert {
    condition     = jsondecode(file("${path.module}/policy.json")).Statement[0].Resource == "*"
    error_message = "The read statement applies to all resources."
  }

  assert {
    condition = (
      toset(jsondecode(file("${path.module}/policy.json")).Statement[1].Action) == toset(["apigateway:GET"]) &&
      !contains(tolist(jsondecode(file("${path.module}/policy.json")).Statement[1].Resource), "*")
    )
    error_message = "API Gateway access is GET only and scoped to named ARN patterns."
  }

  assert {
    condition = alltrue([
      for action in jsondecode(file("${path.module}/policy.json")).Statement[0].Action :
      can(regex("^[a-z0-9-]+:[A-Za-z0-9*]+$", action))
    ])
    error_message = "Every action is a service:Action name."
  }

  assert {
    condition = alltrue([
      for action in jsondecode(file("${path.module}/policy.json")).Statement[0].Action :
      !endswith(action, ":*")
    ])
    error_message = "No action grants a whole service."
  }

  assert {
    condition = (
      length(jsondecode(file("${path.module}/policy.json")).Statement[0].Action) ==
      length(toset(jsondecode(file("${path.module}/policy.json")).Statement[0].Action))
    )
    error_message = "No action is listed twice."
  }

  assert {
    condition = length([
      for forbidden in [
        "s3:GetObject", "s3:GetObjectVersion", "dynamodb:GetItem", "dynamodb:BatchGetItem", "dynamodb:Query",
        "dynamodb:Scan", "kinesis:GetRecords", "kinesis:GetShardIterator", "athena:GetQueryResults",
        "glacier:GetJobOutput", "logs:GetLogEvents", "logs:FilterLogEvents", "lambda:GetFunction",
        "lambda:GetLayerVersion", "lambda:GetLayerVersionByArn", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer",
        "ecr:GetAuthorizationToken", "sts:AssumeRole", "secretsmanager:GetSecretValue", "ssm:GetParameter",
        "ssm:GetParameters", "ssm:GetParametersByPath", "kms:Decrypt", "sqs:ReceiveMessage",
        "rds-data:ExecuteStatement", "codecommit:GetBlob", "codecommit:GetFile", "glue:GetConnection",
        "lightsail:GetInstanceAccessDetails", "lightsail:GetRelationalDatabaseMasterUserPassword",
        "macie2:GetSensitiveDataOccurrences", "redshift:GetClusterCredentials", "redshift:GetClusterCredentialsWithIAM",
        ] : forbidden if anytrue([
          for granted in jsondecode(file("${path.module}/policy.json")).Statement[0].Action :
          granted == forbidden || (endswith(granted, "*") && startswith(forbidden, trimsuffix(granted, "*")))
      ])
    ]) == 0
    error_message = "policy.json grants an action that returns stored data, exactly or through a wildcard."
  }

  assert {
    condition = length(setsubtract(
      toset([
        "appstream:DescribeFleets", "appstream:ListTagsForResource", "bedrock-agentcore:ListMemories",
        "codeartifact:ListPackageVersions", "codeartifact:ListTagsForResource", "codebuild:BatchGetReportGroups",
        "codebuild:ListReportGroups", "codepipeline:ListTagsForResource", "cognito-idp:GetUserPoolMfaConfig",
        "drs:DescribeJobs", "glue:SearchTables", "inspector2:BatchGetFindingDetails", "inspector2:SearchVulnerabilities",
        "oam:GetSinkPolicy", "oam:ListTagsForResource", "servicecatalog:DescribePortfolio",
        "servicecatalog:DescribePortfolioShares", "storagegateway:DescribeSMBFileShares", "support:DescribeServices",
        "logs:GetDataProtectionPolicy", "s3:GetObjectLockConfiguration", "s3:GetAccountPublicAccessBlock",
        "dynamodb:GetResourcePolicy", "amplify:List*", "glue:GetConnections", "glue:GetMLTransforms",
        "lightsail:GetRelationalDatabases", "macie2:GetMacieSession", "macie2:GetAutomatedDiscoveryConfiguration",
      ]),
      toset(jsondecode(file("${path.module}/policy.json")).Statement[0].Action)
    )) == 0
    error_message = "policy.json is missing an action Fencer's scans need."
  }

  assert {
    condition     = length(replace(jsonencode(jsondecode(file("${path.module}/policy.json"))), " ", "")) < 6144
    error_message = "policy.json exceeds the 6,144 character limit for an IAM managed policy."
  }
}

run "content_policy_holds_exactly_the_content_reads" {
  command = plan

  assert {
    condition     = length(jsondecode(file("${path.module}/content_policy.json")).Statement) == 1
    error_message = "content_policy.json has a single statement."
  }

  assert {
    condition = (
      jsondecode(file("${path.module}/content_policy.json")).Statement[0].Effect == "Allow" &&
      jsondecode(file("${path.module}/content_policy.json")).Statement[0].Resource == "*"
    )
    error_message = "The content statement allows on all resources."
  }

  assert {
    condition = toset(jsondecode(file("${path.module}/content_policy.json")).Statement[0].Action) == toset([
      "lambda:GetFunction",
      "lambda:GetLayerVersion",
      "lambda:GetLayerVersionByArn",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:GetAuthorizationToken",
      "logs:FilterLogEvents",
    ])
    error_message = "The content policy changed. Adding or removing a content read is a decision for the customer, so update this list on purpose."
  }

  assert {
    condition     = alltrue([for action in jsondecode(file("${path.module}/content_policy.json")).Statement[0].Action : !endswith(action, "*")])
    error_message = "The content policy grants exact actions, never wildcards."
  }

  assert {
    condition = length(setintersection(
      toset(jsondecode(file("${path.module}/content_policy.json")).Statement[0].Action),
      toset(jsondecode(file("${path.module}/policy.json")).Statement[0].Action)
    )) == 0
    error_message = "A content read appears in the configuration policy, which defeats opting out of content scanning."
  }

  assert {
    condition     = length(replace(jsonencode(jsondecode(file("${path.module}/content_policy.json"))), " ", "")) < 6144
    error_message = "content_policy.json exceeds the 6,144 character limit for an IAM managed policy."
  }
}

run "the_readme_documents_what_the_policies_grant" {
  command = plan

  assert {
    condition = alltrue([
      for action in jsondecode(file("${path.module}/content_policy.json")).Statement[0].Action :
      strcontains(file("${path.module}/README.md"), "`${action}`")
    ])
    error_message = "README.md does not list every action in content_policy.json."
  }

  assert {
    condition = (
      contains(jsondecode(file("${path.module}/policy.json")).Statement[0].Action, "glue:GetConnections") ==
      strcontains(file("${path.module}/README.md"), "`glue:GetConnections`")
    )
    error_message = "README.md must document glue:GetConnections exactly while policy.json grants it, because it can return a connection password."
  }
}

run "both_policies_fit_the_role_policy_quotas" {
  command = plan

  # A role takes at most 10 attached managed policies by default. The module attaches at most 6: the three
  # AWS-managed ones, the configuration policy, the content policy and the resource map policy.
  assert {
    condition     = length(aws_iam_role_policy_attachment.managed) + 3 <= 10
    error_message = "The module attaches more managed policies than a role takes by default."
  }
}
