## terraform-aws-fencer-scanner

Terraform module that provisions the least-privilege, read-only AWS access [Fencer](https://www.fencer.dev)'s
configuration scanning requires. It creates a cross-account IAM role that Fencer assumes (guarded by an
external ID), attaches the required read-only policies, and optionally grants Kubernetes read access for
EKS container scanning.

This is the Infrastructure-as-Code equivalent of the manual console steps shown in the Fencer AWS
connection wizard — apply it instead of clicking through them.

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

After `terraform apply`, paste the `role_arn` output into the AWS connection form in Fencer. Fencer
validates the connection by assuming the role, so a successful connection confirms the trust policy,
external ID, and permissions are all correct.

### Use from Pulumi

Pulumi consumes this module directly — no rewrite. Add it to your project, then instantiate the generated
`Module` component (works in TypeScript, Python, Go, or YAML):

```bash
pulumi package add terraform-module Fencer-Security/fencer-scanner/aws 1.0.0 fencerscanner
```

```ts
import * as fencerscanner from "@pulumi/fencerscanner";

const scanner = new fencerscanner.Module("fencer-scanner", {
  fencer_scanner_principal_arn: "arn:aws:iam::000000000000:role/fencer-scanner",
  external_id: "your-external-id-from-fencer",
});

export const fencerRoleArn = scanner.role_arn;
```

Inputs and outputs mirror the module's variables/outputs documented below.

### What gets created

- A customer-managed policy (`FencerAdditionalViewPrivileges`) with the read-only actions Fencer needs
  (the exact list lives in [`policy.json`](./policy.json)).
- An IAM role (`FencerScannerRole`) whose trust policy allows only the Fencer scanner principal to
  `sts:AssumeRole`, conditioned on your `sts:ExternalId`.
- Attachments of the AWS-managed `ViewOnlyAccess`, `AWSSecurityHubReadOnlyAccess`, and `SecurityAudit`
  policies.
- Optionally, EKS access entries granting `AmazonEKSViewPolicy` (cluster scope) on the clusters you list,
  for container scanning.

`policy.json` is generated from Fencer's single source of truth; the console instructions, this module,
and the CLI setup script all derive from it, so they never drift apart. Do not edit it by hand.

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

Container scanning for ECS, Lambda, and ECR needs no extra configuration — it is covered by the read-only
policy above. Only EKS requires the access entries enabled here. Clusters must use the `API` or
`API_AND_CONFIG_MAP` authentication mode.

### Custom permissions

By default the module attaches Fencer's read policy (`policy.json`). If you'd rather control exactly what
Fencer can read — for example, to keep it out of your container images and clusters — supply
`override_policy_json` to replace the customer-managed policy wholesale. It's all-or-nothing: either the
default, or a document you own.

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

> **Notes:** When you override, you own keeping the policy aligned with what Fencer needs — removing
> permissions may cause scan gaps. This replaces only the *customer-managed* policy; the AWS-managed
> `ViewOnlyAccess`, `AWSSecurityHubReadOnlyAccess`, and `SecurityAudit` policies are still attached (they
> provide the bulk of the read coverage), so they continue to grant broad `describe`/`list` metadata.

### Inputs

| Name | Description | Type | Default | Required |
| --- | --- | --- | --- | :---: |
| `fencer_scanner_principal_arn` | Fencer principal ARN allowed to assume the role (from the Fencer app). | `string` | n/a | yes |
| `external_id` | STS external ID Fencer generated for this connection (from the Fencer app). | `string` | n/a | yes |
| `role_name` | Name of the IAM role Fencer assumes. | `string` | `"FencerScannerRole"` | no |
| `policy_name` | Name of the customer-managed read-only policy. | `string` | `"FencerAdditionalViewPrivileges"` | no |
| `role_path` | Path for the IAM role and policy. | `string` | `"/"` | no |
| `role_description` | Description applied to the IAM role. | `string` | `"Cross-account read-only access for Fencer configuration scanning."` | no |
| `override_policy_json` | Full IAM policy document (JSON) to use instead of Fencer's default read policy. | `string` | `null` | no |
| `enable_eks_container_scanning` | Grant EKS Kubernetes read access for container scanning. | `bool` | `false` | no |
| `eks_cluster_names` | EKS clusters to grant read access to when the above is enabled. | `list(string)` | `[]` | no |
| `tags` | Tags to apply to the created IAM resources. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| --- | --- |
| `role_arn` | ARN of the created IAM role — paste into Fencer. |
| `role_name` | Name of the created IAM role. |
| `external_id` | The external ID configured on the trust policy. |

### Requirements

- Terraform `>= 1.5`
- AWS provider `>= 5.0`

### License

[MIT](./LICENSE)
