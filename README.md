# terraform-aws-baseline

**Last updated:** 2026-05-02
**Pinned to:** Terraform 1.10.4, AWS provider 5.80.x, OpenTofu 1.8+ compatible.

The reference baseline that the FactualMinds post [The Terraform Command Cheat Sheet for AWS Engineers (2026 Edition)](https://www.factualminds.com/blog/terraform-commands-cheat-sheet-aws-2026/) points to. It exists so you can `git clone` and read a working example of every modern primitive the post recommends, then steal the pieces you need.

## What this is

A self-contained Terraform configuration that demonstrates the 2026 idioms on AWS: S3-native state locking (no DynamoDB), KMS-CMK-encrypted state, customer-managed `default_tags` enforced via `precondition`, OIDC role for GitHub Actions (no long-lived access keys), an `import {}` and `removed {}` example, a `Makefile` wrapping the commands the post describes, and a 3-AZ public/private/IPv6 VPC with NAT only in `dev` so the plan output reflects opinions, not autopilot defaults.

It is intentionally not a module. Everything is at the root so a reader sees the wiring.

## Why these defaults

- **S3-native state locking (`use_lockfile = true`) over DynamoDB.** Terraform 1.10 made the lock table optional. New deployments skip the second AWS service, the IAM grants that come with it, and the failure mode of "lock-table-deleted-by-mistake-during-cleanup." Trade-off: you must be on Terraform 1.10+ / OpenTofu 1.8+. If you're stuck on 1.9 or earlier, keep DynamoDB and migrate when you upgrade — both work.
- **KMS-CMK over SSE-S3 for the state-tooling bucket.** The state-tooling bucket holds saved tfplans and exported state snapshots, which contain everything Terraform knows about your AWS account. CMK gives you key rotation, key-grant audit, and per-environment key isolation that SSE-S3 doesn't.
- **`default_tags` defined at the provider level, sourced from a local.** One source of truth for `Project`, `Environment`, `Owner`, `CostCenter`, `ManagedBy`. Adding a tag means editing `locals.tf` once, not chasing every resource.
- **Owner + cost center enforced via `precondition`, not just provider tags.** `default_tags` happily attaches an empty string. The `null_resource.tag_guard` precondition fails the plan if `var.owner` is blank or `var.cost_center` doesn't match `CC-NNNN`, before any AWS API call.
- **Environment validation pinned to `dev` / `staging` / `prod`.** No free-text "uat-temp-2026" environments leaking into your tag taxonomy and chargeback reports.
- **OIDC role for GitHub Actions, scoped to one repo and one ref.** Long-lived access keys are the single most common AWS-credential leak in public GitHub history. The role's trust policy condition is `repo:<owner>/<repo>:ref:refs/heads/main` — widen it deliberately, not by accident.
- **`import {}` block over `terraform import` CLI.** Plannable, reviewable in PRs, pairs with `terraform plan -generate-config-out=imported.tf` to scaffold the resource code automatically.
- **`removed {}` block over `terraform state rm` CLI.** Same reason: a removal that lives in git is a removal you can audit six months later.
- **NAT gateway in `dev` only by default.** A NAT in three AZs at us-east-1 list price is roughly $96/mo before data processing. Production VPCs in larger orgs typically egress through Transit Gateway / a centralised egress account, so the NAT belongs in *that* configuration, not this one.

## Usage

```bash
git clone <this-repo> terraform-aws-baseline
cd terraform-aws-baseline

# 1. Fill in the values for your account.
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars

# 2. Provision a state bucket + KMS key out of band, then point the
#    backend at them via a backend.hcl file.
cat > backend.hcl <<EOF
bucket     = "acme-tf-state-prod"
key        = "baseline/terraform.tfstate"
region     = "us-east-1"
kms_key_id = "arn:aws:kms:us-east-1:111111111111:key/<key-id>"
EOF

# 3. Standard flow.
make init      # terraform init -backend-config=backend.hcl
make plan      # terraform plan -var-file=terraform.tfvars -out=tfplan
make apply     # terraform apply tfplan

# Cross-platform CI lockfile (Linux + macOS, x86_64 + arm64):
make lockfile-multiplatform

# Tear it back down:
make destroy
```

`make help` prints every target. `make state-mv SRC=... DST=...` is wired but the `moved {}` HCL block is the recommended path; the CLI form is there for emergencies.

To run on **OpenTofu** instead of Terraform: `TF=tofu make plan`. Every command in the Makefile is interchangeable.

## What this is NOT

This repo is the *foundation*, not a turnkey landing zone. Specifically out of scope:

- **Multi-account governance / Control Tower / Organizations SCPs.** A real enterprise baseline starts with an account vending machine and applies SCPs *before* any of this lands. We cover that in [AWS Managed Services](https://www.factualminds.com/services/aws-managed-services/).
- **Drift detection.** Nothing here runs `terraform plan -refresh-only` on a schedule against the deployed state. Wire that into your CI separately — pattern is in [Safe Terraform Apply Workflows](https://www.factualminds.com/blog/safe-terraform-apply-workflows-approval-gates-aws/).
- **FinOps tagging governance.** The five default tags here are the minimum. A real chargeback regime needs `BusinessUnit`, `DataClassification`, `Compliance`, and an SCP that denies untagged resource creation. Out of scope for this artifact.
- **Secrets handling.** The post covers ephemeral resources and `password_wo` for RDS — see the cheat sheet for the pattern. We deliberately don't ship an RDS instance here so the example plan stays cheap to apply.
- **CI workflow file.** No `.github/workflows/` directory. The OIDC role is here; wiring up the `aws-actions/configure-aws-credentials` step is yours to write per-pipeline.
- **Terraform module testing.** No `*.tftest.hcl` files. If you fork this into a shared module, add `terraform test` coverage before you publish — see the cheat-sheet section on `terraform test`.

If any of those gaps are your real problem, [talk to an architect](https://www.factualminds.com/contact-us/).

## Versions tested

Confirmed running cleanly against an empty AWS account on 2026-05-02:

| Tool                | Version       | Notes                                  |
| ------------------- | ------------- | -------------------------------------- |
| Terraform           | 1.10.4        | Pinned in `.terraform-version`         |
| OpenTofu            | 1.8.6         | `TF=tofu make plan` works identically  |
| AWS provider        | 5.80.0        | `~> 5.80` constraint in `versions.tf`  |
| Random provider     | 3.6.3         | For unique state-tooling bucket suffix |
| TLS provider        | 4.0.6         | Reads GitHub OIDC thumbprint           |
| Null provider       | 3.2.3         | Hosts the tag-enforcement precondition |
| tfsec               | 1.28.x        | Optional, invoked via `make tfsec`     |
| tflint              | 0.55.x        | Optional, invoked via `make tflint`    |

The example resources plan against a fresh AWS account in a single region. The only resource that can collide globally is the state-tooling bucket; `random_pet` appends a two-word suffix so a `make plan` from a clean checkout produces a unique name without manual editing.

## Manual steps required before first run

1. **Create the state bucket and KMS CMK out of band.** Terraform can't bootstrap its own backend. A 30-line bootstrap module or a one-time AWS CLI script is fine — what matters is that the bucket has versioning enabled, public access blocked, and the CMK referenced in `backend.hcl`.
2. **Set `var.github_repository` to a real `owner/repo`.** The OIDC role's trust policy embeds it; an invalid value plans cleanly but produces an unusable role.
3. **Confirm AWS credentials before `make init`.** `aws sts get-caller-identity` should return the account you expect — Terraform's credential errors at `init` time are almost always the AWS chain, not Terraform itself.
