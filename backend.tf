# S3-native state locking (Terraform 1.10+ / OpenTofu 1.8+).
#
# We deliberately do NOT declare a DynamoDB lock table. `use_lockfile = true`
# instructs Terraform to take a lock by writing a `<key>.tflock` object next
# to the state file in S3, using S3's strong read-after-write consistency.
#
# Migration path from a DynamoDB-locked backend:
#   1. Add `use_lockfile = true` to this block.
#   2. Remove `dynamodb_table = "..."` from this block.
#   3. Run `terraform init -reconfigure`.
#   4. Verify a fresh `terraform plan` acquires and releases an S3 lock object.
#   5. Schedule the DynamoDB lock table for deletion after one full release cycle.
#
# Backend config blocks cannot interpolate variables, so the bucket name, key,
# region, and KMS key ARN are supplied via `-backend-config` flags or a
# `backend.hcl` file. Example:
#
#   terraform init \
#     -backend-config="bucket=acme-tf-state-prod" \
#     -backend-config="key=baseline/terraform.tfstate" \
#     -backend-config="region=us-east-1" \
#     -backend-config="kms_key_id=arn:aws:kms:us-east-1:111111111111:key/abc..."

terraform {
  backend "s3" {
    encrypt      = true
    use_lockfile = true
  }
}
