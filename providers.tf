# The OWNER tag is enforced via a `precondition` block in main.tf — the
# provider attaches it to every supported AWS resource, but the precondition
# guarantees the variable is non-empty before any resource is planned.

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.default_tags
  }
}
