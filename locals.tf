locals {
  name_prefix = "${var.project}-${var.environment}"

  default_tags = {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    CostCenter  = var.cost_center
    ManagedBy   = "terraform"
  }

  # NAT gateways are expensive (~$32/mo per AZ at us-east-1 list price plus
  # data processing). We provision a single NAT in dev only, none in
  # higher environments by default — production VPCs typically pair with
  # Transit Gateway / centralised egress.
  nat_gateway_count = var.environment == "dev" ? 1 : 0

  azs = slice(data.aws_availability_zones.available.names, 0, 3)
}
