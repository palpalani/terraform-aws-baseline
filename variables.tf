variable "aws_region" {
  description = "AWS region for all resources in this configuration."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project identifier used as a name prefix and in default tags."
  type        = string
  default     = "baseline"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,30}[a-z0-9]$", var.project))
    error_message = "project must be lowercase, start with a letter, end alphanumeric, and be 3-32 chars (a-z, 0-9, -)."
  }
}

variable "environment" {
  description = "Deployment environment. One of: dev, staging, prod."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be exactly one of: dev, staging, prod."
  }
}

variable "owner" {
  description = "Email or team identifier responsible for these resources. Required, no default."
  type        = string

  validation {
    condition     = length(trimspace(var.owner)) > 0
    error_message = "owner must be a non-empty string (email or team handle)."
  }
}

variable "cost_center" {
  description = "Cost center code for chargeback. Format: CC-<4 digits>."
  type        = string

  validation {
    condition     = can(regex("^CC-[0-9]{4}$", var.cost_center))
    error_message = "cost_center must match the pattern CC-NNNN (e.g. CC-1042)."
  }
}

variable "vpc_cidr" {
  description = "IPv4 CIDR block for the VPC."
  type        = string
  default     = "10.42.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "github_repository" {
  description = "GitHub repo allowed to assume the OIDC role, in 'owner/repo' format."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository must be in 'owner/repo' format."
  }
}

variable "github_oidc_branch" {
  description = "Git ref the GitHub Actions OIDC role is restricted to. Default: main."
  type        = string
  default     = "main"
}
