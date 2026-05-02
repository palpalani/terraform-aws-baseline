output "vpc_id" {
  description = "ID of the baseline VPC."
  value       = aws_vpc.this.id
}

output "public_subnet_ids" {
  description = "IDs of the three public subnets, ordered by AZ."
  value       = [for s in aws_subnet.public : s.id]
}

output "private_subnet_ids" {
  description = "IDs of the three private subnets, ordered by AZ."
  value       = [for s in aws_subnet.private : s.id]
}

output "state_bucket_name" {
  description = "Name of the KMS-encrypted state-tooling bucket (saved plans, lockfiles, exported state snapshots)."
  value       = aws_s3_bucket.state_tooling.id
}

output "github_oidc_role_arn" {
  description = "ARN of the IAM role assumable by GitHub Actions via OIDC."
  value       = aws_iam_role.github_oidc.arn
}
