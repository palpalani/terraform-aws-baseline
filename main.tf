data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_partition" "current" {}

# ---------------------------------------------------------------------------
# Tag enforcement precondition
#
# `default_tags` on the provider doesn't fail the plan when a tag is empty —
# it just attaches the empty value. This null_resource fires a precondition
# during plan so a missing OWNER blocks the run before any AWS API call.
# ---------------------------------------------------------------------------

resource "null_resource" "tag_guard" {
  lifecycle {
    precondition {
      condition     = length(trimspace(var.owner)) > 0
      error_message = "Tag enforcement: var.owner must be set (it propagates to default_tags.Owner)."
    }
    precondition {
      condition     = can(regex("^CC-[0-9]{4}$", var.cost_center))
      error_message = "Tag enforcement: var.cost_center must match CC-NNNN (it propagates to default_tags.CostCenter)."
    }
  }
}

# ---------------------------------------------------------------------------
# VPC: 3 public + 3 private subnets across 3 AZs, IPv6 enabled, NAT in dev only
# ---------------------------------------------------------------------------

resource "aws_vpc" "this" {
  cidr_block                       = var.vpc_cidr
  assign_generated_ipv6_cidr_block = true
  enable_dns_support               = true
  enable_dns_hostnames             = true

  tags = {
    Name = "${local.name_prefix}-vpc"
  }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${local.name_prefix}-igw"
  }
}

resource "aws_subnet" "public" {
  for_each = { for idx, az in local.azs : tostring(idx) => { idx = idx, az = az } }

  vpc_id                          = aws_vpc.this.id
  availability_zone               = each.value.az
  cidr_block                      = cidrsubnet(var.vpc_cidr, 8, each.value.idx)
  ipv6_cidr_block                 = cidrsubnet(aws_vpc.this.ipv6_cidr_block, 8, each.value.idx)
  assign_ipv6_address_on_creation = true
  map_public_ip_on_launch         = false

  tags = {
    Name                     = "${local.name_prefix}-public-${each.value.az}"
    Tier                     = "public"
    "kubernetes.io/role/elb" = "1"
  }
}

resource "aws_subnet" "private" {
  for_each = { for idx, az in local.azs : tostring(idx) => { idx = idx, az = az } }

  vpc_id                          = aws_vpc.this.id
  availability_zone               = each.value.az
  cidr_block                      = cidrsubnet(var.vpc_cidr, 8, each.value.idx + 100)
  ipv6_cidr_block                 = cidrsubnet(aws_vpc.this.ipv6_cidr_block, 8, each.value.idx + 100)
  assign_ipv6_address_on_creation = true

  tags = {
    Name                              = "${local.name_prefix}-private-${each.value.az}"
    Tier                              = "private"
    "kubernetes.io/role/internal-elb" = "1"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  route {
    ipv6_cidr_block = "::/0"
    gateway_id      = aws_internet_gateway.this.id
  }

  tags = {
    Name = "${local.name_prefix}-rt-public"
  }
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

resource "aws_eip" "nat" {
  count = local.nat_gateway_count

  domain = "vpc"

  tags = {
    Name = "${local.name_prefix}-nat-eip-${count.index}"
  }

  depends_on = [aws_internet_gateway.this]
}

resource "aws_nat_gateway" "this" {
  count = local.nat_gateway_count

  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = values(aws_subnet.public)[count.index].id

  tags = {
    Name = "${local.name_prefix}-nat-${count.index}"
  }

  depends_on = [aws_internet_gateway.this]
}

resource "aws_route_table" "private" {
  for_each = aws_subnet.private

  vpc_id = aws_vpc.this.id

  dynamic "route" {
    for_each = local.nat_gateway_count > 0 ? [1] : []

    content {
      cidr_block     = "0.0.0.0/0"
      nat_gateway_id = aws_nat_gateway.this[0].id
    }
  }

  tags = {
    Name = "${local.name_prefix}-rt-private-${each.value.availability_zone}"
  }
}

resource "aws_route_table_association" "private" {
  for_each = aws_subnet.private

  subnet_id      = each.value.id
  route_table_id = aws_route_table.private[each.key].id
}

# ---------------------------------------------------------------------------
# State-tooling bucket: KMS-CMK encrypted, versioned, public-access blocked.
# This is a workspace bucket for things like saved tfplans, not the state
# bucket itself (that lives in backend.tf and is provisioned out of band).
# ---------------------------------------------------------------------------

resource "random_pet" "bucket_suffix" {
  length    = 2
  separator = "-"
}

resource "aws_kms_key" "state_tooling" {
  description             = "${local.name_prefix} state tooling bucket CMK"
  deletion_window_in_days = 30
  enable_key_rotation     = true
}

resource "aws_kms_alias" "state_tooling" {
  name          = "alias/${local.name_prefix}-state-tooling"
  target_key_id = aws_kms_key.state_tooling.key_id
}

resource "aws_s3_bucket" "state_tooling" {
  bucket = "${local.name_prefix}-state-tooling-${random_pet.bucket_suffix.id}"
}

resource "aws_s3_bucket_versioning" "state_tooling" {
  bucket = aws_s3_bucket.state_tooling.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state_tooling" {
  bucket = aws_s3_bucket.state_tooling.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.state_tooling.arn
    }

    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "state_tooling" {
  bucket = aws_s3_bucket.state_tooling.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ---------------------------------------------------------------------------
# GitHub Actions OIDC role
# ---------------------------------------------------------------------------

data "tls_certificate" "github" {
  url = "https://token.actions.githubusercontent.com/.well-known/openid-configuration"
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]

  # AWS now validates GitHub's OIDC chain server-side, so the thumbprint is
  # advisory. We populate it from the live cert chain rather than hard-coding
  # a hex string that drifts when GitHub rotates intermediates.
  thumbprint_list = [data.tls_certificate.github.certificates[length(data.tls_certificate.github.certificates) - 1].sha1_fingerprint]
}

data "aws_iam_policy_document" "github_oidc_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repository}:ref:refs/heads/${var.github_oidc_branch}"]
    }
  }
}

resource "aws_iam_role" "github_oidc" {
  name               = "${local.name_prefix}-github-oidc"
  assume_role_policy = data.aws_iam_policy_document.github_oidc_assume.json
  description        = "Assumed by GitHub Actions in ${var.github_repository} on ref refs/heads/${var.github_oidc_branch}"
}

# Intentionally narrow: read-only by default. Widen per-pipeline rather than
# attaching AdministratorAccess here.
resource "aws_iam_role_policy_attachment" "github_oidc_readonly" {
  role       = aws_iam_role.github_oidc.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/ReadOnlyAccess"
}

# ---------------------------------------------------------------------------
# Modern primitives: example `import {}` and `removed {}` blocks
#
# Both are commented out by design — uncomment, edit, then run
# `terraform plan -generate-config-out=imported.tf` (for imports) before apply.
# ---------------------------------------------------------------------------

# import {
#   to = aws_s3_bucket.legacy_logs
#   id = "acme-legacy-cloudtrail-logs"
# }

# removed {
#   from = aws_s3_bucket.deprecated
#
#   lifecycle {
#     destroy = false
#   }
# }
