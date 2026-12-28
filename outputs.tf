output "api" {
  description = "Per API environment: URL, server, fixed outbound IP, secret to fill and media bucket."
  value = { for key, api in module.api : key => {
    url          = api.url
    instance_id  = api.instance_id
    outbound_ip  = api.outbound_ip
    secret_name  = api.secret_name
    media_bucket = api.media_bucket
  } }
}

output "sites" {
  description = "Per site: URLs, function to deploy to and secret to fill."
  value = { for key, site in module.site : key => {
    urls          = site.urls
    function_name = site.function_name
    secret_name   = site.secret_name
  } }
}

output "database" {
  description = "Endpoint, and the secret holding the admin password."
  value = {
    endpoint         = module.database.endpoint
    admin_secret_arn = module.database.admin_secret_arn
  }
}

output "allowed_ips_parameter" {
  description = "SSM parameter with the addresses that may open restricted sites."
  value       = one(module.ip_allowlist[*].parameter_name)
}

output "deploy_role_arns" {
  description = "Values for AWS_DEPLOY_ROLE_ARN in GitHub Environments."
  value = {
    api   = { for key, role in module.api_deploy_role : key => role.arn }
    sites = { for key, role in module.site_deploy_role : key => role.arn }
  }
}
