locals {
  name = var.project_name
  tags = {
    Project     = var.project_name
    Environment = "learning"
    ManagedBy   = "terraform"
  }
}

data "aws_caller_identity" "current" {}

data "aws_availability_zones" "available" {
  state = "available"
}
