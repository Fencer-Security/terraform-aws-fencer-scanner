## terraform-aws-fencer-scanner

Terraform module that sets up the least-privilege, read-only AWS access that [Fencer](https://www.fencer.dev)
needs for configuration scanning. It creates a cross-account IAM role that Fencer assumes with an external ID,
attaches the read-only policies, and can grant Kubernetes read access for EKS container scanning.

The configuration policy reads configuration, not stored data, with one exception: `glue:GetConnections`.
Fencer's AWS Glue connection check needs it, and it returns connection properties that can include a password.
To withhold it, pass `override_policy_json` without that action. The Glue connection check then cannot run.

A second policy, attached by default, lets Fencer read stored content for secret and vulnerability scanning:
Lambda code and layers, container image layers, and CloudWatch log events. Set `enable_content_scanning = false`
to leave it out.

The module replaces the manual console steps in the Fencer AWS connection wizard. Apply it instead of clicking
through them.

### Usage

```hcl
module "fencer_scanner" {
  source  = "Fencer-Security/fencer-scanner/aws"
  version = "~> 1.0"

  # Copy both values from the AWS connection instructions in the Fencer app.
  fencer_scanner_principal_arn = "arn:aws:iam::000000000000:role/fencer-scanner"
  external_id                  = "your-external-id-from-fencer"
}

output "fencer_role_arn" {
  value = module.fencer_scanner.role_arn
}
```

After `terraform apply`, paste the `role_arn` output into the AWS connection form in Fencer. Fencer validates
the connection by assuming the role, so a successful connection confirms the trust policy, external ID, and
permissions.

### Use from Pulumi

Pulumi uses this module directly, with no rewrite. Add it to your project, then create the generated `Module`
component. This works in TypeScript, Python, Go, and YAML.

```bash
pulumi package add terraform-module Fencer-Security/fencer-scanner/aws 1.1.0 fencerscanner
```

```ts
import * as fencerscanner from "@pulumi/fencerscanner";

const scanner = new fencerscanner.Module("fencer-scanner", {
  fencer_scanner_principal_arn: "arn:aws:iam::000000000000:role/fencer-scanner",
  external_id: "your-external-id-from-fencer",
});

export const fencerRoleArn = scanner.role_arn;
```

Inputs and outputs match the module variables and outputs below.

### What the module creates

- A customer-managed policy (`FencerAdditionalViewPrivileges`) with the read-only configuration actions Fencer
  needs. The full list is in [`policy.json`](./policy.json). No action in it returns stored data, except
  `glue:GetConnections` (see above).
- A customer-managed policy (`FencerContentScanPrivileges`) with the content reads in
  [`content_policy.json`](./content_policy.json). Skipped when `enable_content_scanning` is `false`.
- An IAM role (`FencerScannerRole`). Its trust policy allows only the Fencer scanner principal to call
  `sts:AssumeRole`, and only with your `sts:ExternalId`.
- Attachments for both customer-managed policies and for the AWS-managed `ViewOnlyAccess`,
  `AWSSecurityHubReadOnlyAccess`, and `SecurityAudit` policies.
- Optional: a customer-managed policy (`FencerResourceMapReadPrivileges`) that grants `s3:GetObject` on the
  resource map objects and `kms:Decrypt` on the keys you list. Created only when you set
  `resource_map_object_arns` or `resource_map_kms_key_arns`.
- Optional: EKS access entries that grant `AmazonEKSViewPolicy` (cluster scope) on the clusters you list, for
  container scanning.

`policy.json` and `content_policy.json` are generated from a single source in Fencer. The console instructions,
this module, and the CLI setup script all derive from that source, so they stay in sync. Do not edit these
files by hand.

### What the content policy allows

`content_policy.json` grants exactly these actions, on all resources, with no wildcards:

| Action | What it lets Fencer do |
| --- | --- |
| `lambda:GetFunction` | Download a Lambda function's code and read its container image URI, for secret checks and to link functions to images. |
| `lambda:GetLayerVersion` | Download Lambda layer content, for secret checks. |
| `lambda:GetLayerVersionByArn` | Download Lambda layer content from a layer ARN, for secret checks. |
| `ecr:BatchGetImage` | Read container image manifests, for secret checks and vulnerability scanning. |
| `ecr:GetDownloadUrlForLayer` | Download container image layers, for secret checks and vulnerability scanning. |
| `ecr:GetAuthorizationToken` | Sign in to the account's container registry so Fencer can pull images. |
| `logs:FilterLogEvents` | Read CloudWatch log events, for secret checks. |

### Configuration-only scanning

```hcl
module "fencer_scanner" {
  source  = "Fencer-Security/fencer-scanner/aws"
  version = "~> 1.1"

  fencer_scanner_principal_arn = "arn:aws:iam::000000000000:role/fencer-scanner"
  external_id                  = "your-external-id-from-fencer"

  enable_content_scanning = false
}
```

Without the content policy, Fencer cannot read Lambda code, container image layers, or log events. Also mark
the connection configuration-only in Fencer, so it reports those checks as not run and does not pull container
images. If you change `enable_content_scanning` from `true` to `false`, the next apply detaches and deletes the
content policy.

### Upgrade from 1.0

Version 1.1 splits the policy in two and narrows the configuration policy. With the same inputs,
`terraform plan` on an existing 1.0 deployment shows:

```text
aws_iam_policy.additional_view will be updated in-place
aws_iam_policy.content_scan[0] will be created
aws_iam_role_policy_attachment.content_scan[0] will be created
Plan: 2 to add, 1 to change, 0 to destroy.
```

- `FencerAdditionalViewPrivileges` updates in place. It drops the content reads and broad wildcards such as
  `s3:Get*`, `lambda:Get*`, `ecr:Get*`, and `logs:Get*`, and it adds the latest read-only actions.
- `FencerContentScanPrivileges` is created and attached, so Fencer still reads Lambda code and layers,
  container image layers, and CloudWatch log events.
- Nothing is destroyed. The role and its trust policy do not change.
- To keep Fencer out of stored content, set `enable_content_scanning = false` before you apply. The plan then
  shows only the in-place update of the configuration policy. Also mark the connection configuration-only in
  Fencer.

### Container scanning (optional)

```hcl
module "fencer_scanner" {
  source  = "Fencer-Security/fencer-scanner/aws"
  version = "~> 1.0"

  fencer_scanner_principal_arn = "arn:aws:iam::000000000000:role/fencer-scanner"
  external_id                  = "your-external-id-from-fencer"

  enable_eks_container_scanning = true
  eks_cluster_names             = ["production-cluster"]
}
```

Container scanning for ECS, Lambda, and ECR needs no extra configuration. The content policy, attached by
default, covers it. Only EKS needs the access entries above. Clusters must use the `API` or
`API_AND_CONFIG_MAP` authentication mode.

### Resource maps in S3 (optional)

Fencer can pull your resource map from an S3 object with the scanner role. List the objects, and the KMS keys
that encrypt them if they use SSE-KMS:

```hcl
module "fencer_scanner" {
  source  = "Fencer-Security/fencer-scanner/aws"
  version = "~> 1.2"

  fencer_scanner_principal_arn = "arn:aws:iam::000000000000:role/fencer-scanner"
  external_id                  = "your-external-id-from-fencer"

  resource_map_object_arns  = ["arn:aws:s3:::my-terraform-artifacts/fencer/resource-map.json"]
  resource_map_kms_key_arns = ["arn:aws:kms:us-east-1:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"]
}
```

The module adds a separate policy, `FencerResourceMapReadPrivileges`, with `s3:GetObject` on those objects
only and `kms:Decrypt` on those keys only. Object ARNs can use `*` in the key, such as
`arn:aws:s3:::my-bucket/fencer/*`. Use key ARNs, not alias ARNs. With both inputs empty (the default), the
module creates no extra policy and the plan does not change. If the bucket or key is in another account, its
bucket policy or key policy must also allow the scanner role.

### Custom permissions

By default the module attaches Fencer's configuration policy (`policy.json`) and content policy
(`content_policy.json`). To control exactly what Fencer can read, set `override_policy_json`. It replaces the
whole configuration policy: you get either the default or a document you own, never a merge of the two. To keep
Fencer out of stored content such as container images, set `enable_content_scanning = false`.

```hcl
module "fencer_scanner" {
  source  = "Fencer-Security/fencer-scanner/aws"
  version = "~> 1.0"

  fencer_scanner_principal_arn = "arn:aws:iam::000000000000:role/fencer-scanner"
  external_id                  = "your-external-id-from-fencer"

  # Start from policy.json, drop what you don't want, pass the result here.
  override_policy_json = file("${path.module}/my-fencer-policy.json")
}
```

> **Notes:** When you override the policy, you are responsible for keeping it aligned with what Fencer needs.
> Removing permissions can leave gaps in scan coverage. The override replaces only the configuration policy, not
> the content policy. The AWS-managed `ViewOnlyAccess`, `AWSSecurityHubReadOnlyAccess`, and `SecurityAudit`
> policies stay attached. They provide most of the read coverage, so they still grant broad `describe`/`list`
> metadata.

### Inputs

| Name | Description | Type | Default | Required |
| --- | --- | --- | --- | :---: |
| `fencer_scanner_principal_arn` | Fencer principal ARN allowed to assume the role (from the Fencer app). | `string` | n/a | yes |
| `external_id` | STS external ID Fencer generated for this connection (from the Fencer app). | `string` | n/a | yes |
| `role_name` | Name of the IAM role Fencer assumes. | `string` | `"FencerScannerRole"` | no |
| `policy_name` | Name of the customer-managed read-only configuration policy. | `string` | `"FencerAdditionalViewPrivileges"` | no |
| `enable_content_scanning` | Attach the content policy for secret and vulnerability scanning of stored content. | `bool` | `true` | no |
| `content_policy_name` | Name of the customer-managed content policy. | `string` | `"FencerContentScanPrivileges"` | no |
| `role_path` | Path for the IAM role and policy. | `string` | `"/"` | no |
| `role_description` | Description applied to the IAM role. | `string` | `"Cross-account read-only access for Fencer configuration scanning."` | no |
| `override_policy_json` | Full IAM policy document (JSON) to use instead of Fencer's default configuration policy. | `string` | `null` | no |
| `resource_map_object_arns` | S3 object ARNs of your resource maps. Grants `s3:GetObject` on these objects only. | `list(string)` | `[]` | no |
| `resource_map_kms_key_arns` | KMS key ARNs that encrypt the resource map objects. Grants `kms:Decrypt` on these keys only. | `list(string)` | `[]` | no |
| `resource_map_policy_name` | Name of the customer-managed resource map policy. | `string` | `"FencerResourceMapReadPrivileges"` | no |
| `enable_eks_container_scanning` | Grant EKS Kubernetes read access for container scanning. | `bool` | `false` | no |
| `eks_cluster_names` | EKS clusters to grant read access to when `enable_eks_container_scanning` is `true`. | `list(string)` | `[]` | no |
| `tags` | Tags to apply to the created IAM resources. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| --- | --- |
| `role_arn` | ARN of the created IAM role. Paste it into Fencer. |
| `role_name` | Name of the created IAM role. |
| `external_id` | External ID configured on the trust policy. |

### Requirements

- Terraform `>= 1.5`
- AWS provider `>= 5.0`

### Testing

```bash
terraform init -backend=false
terraform test                  # mocked provider: variables, resources, trust policy, policy-file properties
tests/integration/run.sh        # real AWS provider against a moto server
```

`terraform test` needs Terraform 1.7 or later. The integration script needs the AWS CLI, Python 3, and either
`pip install 'moto[server]==5.2.6'` or `uvx`. It applies the module, checks what the emulated IAM API stored,
turns content scanning off and on, and destroys everything. Moto does not evaluate IAM policies, so
`tests/policy.tftest.hcl` checks what the policies allow offline.

### License

[MIT](./LICENSE)
