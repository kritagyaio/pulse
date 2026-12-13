# ---------------------------------------------------------------------------
# CloudWatch Container Insights + application logs.
#
# The amazon-cloudwatch-observability EKS add-on installs the CloudWatch agent
# (CPU/memory/pod metrics) and Fluent Bit (container logs). The add-on pods
# assume an IAM role through IRSA.
# ---------------------------------------------------------------------------
module "cloudwatch_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.44"

  role_name = "${local.name}-cloudwatch-observability"

  role_policy_arns = {
    cloudwatch_agent = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
  }

  oidc_providers = {
    main = {
      provider_arn = module.eks.oidc_provider_arn
      namespace_service_accounts = [
        "amazon-cloudwatch:cloudwatch-agent",
        "amazon-cloudwatch:fluent-bit",
      ]
    }
  }

  tags = local.tags
}

resource "aws_eks_addon" "cloudwatch_observability" {
  cluster_name                = module.eks.cluster_name
  addon_name                  = "amazon-cloudwatch-observability"
  service_account_role_arn    = module.cloudwatch_irsa.iam_role_arn
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "PRESERVE"

  depends_on = [module.eks]
}
