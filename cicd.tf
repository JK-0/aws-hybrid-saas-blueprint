# Roles for GitHub Actions, created only for entries that set github_repository.

locals {
  api_deploys  = { for key, env in var.api_environments : key => env.github_repository if env.github_repository != null }
  site_deploys = { for key, site in var.sites : key => site if site.github_repository != null }
  any_deploys  = length(local.api_deploys) + length(local.site_deploys) > 0

  oidc_provider_arn = one(concat(
    aws_iam_openid_connect_provider.github[*].arn,
    data.aws_iam_openid_connect_provider.github[*].arn,
  ))
}

resource "aws_iam_openid_connect_provider" "github" {
  count = local.any_deploys && var.create_github_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = local.any_deploys && !var.create_github_oidc_provider ? 1 : 0

  url = "https://token.actions.githubusercontent.com"
}

# The API is deployed by a shell command sent through Systems Manager, to this
# environment's server only.
data "aws_iam_policy_document" "api_deploy" {
  for_each = local.api_deploys

  statement {
    sid     = "RunDeployCommand"
    actions = ["ssm:SendCommand"]
    resources = [
      module.api[each.key].instance_arn,
      "arn:aws:ssm:${var.region}::document/AWS-RunShellScript",
    ]
  }

  # This action does not support resource-level permissions.
  statement {
    sid       = "ReadResult"
    actions   = ["ssm:GetCommandInvocation"]
    resources = ["*"]
  }
}

module "api_deploy_role" {
  source   = "./modules/github_deploy_role"
  for_each = local.api_deploys

  name               = "${var.project}-deploy-api-${each.key}"
  oidc_provider_arn  = local.oidc_provider_arn
  repository         = each.value
  github_environment = each.key
  policy_json        = data.aws_iam_policy_document.api_deploy[each.key].json
}

data "aws_iam_policy_document" "site_deploy" {
  for_each = local.site_deploys

  statement {
    sid       = "UpdateCode"
    actions   = ["lambda:UpdateFunctionCode", "lambda:GetFunctionConfiguration", "lambda:GetFunction"]
    resources = [module.site[each.key].function_arn]
  }
}

module "site_deploy_role" {
  source   = "./modules/github_deploy_role"
  for_each = local.site_deploys

  name               = "${var.project}-deploy-${each.key}"
  oidc_provider_arn  = local.oidc_provider_arn
  repository         = each.value.github_repository
  github_environment = each.value.environment
  policy_json        = data.aws_iam_policy_document.site_deploy[each.key].json
}
