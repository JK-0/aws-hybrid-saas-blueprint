data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

data "aws_route53_zone" "this" {
  name = var.domain_name
}

locals {
  tags = {
    project    = var.project
    managed-by = "terraform"
  }

  site_hostnames = {
    for key, site in var.sites : key => [
      for sub in site.subdomains : sub == "@" ? var.domain_name : "${sub}.${var.domain_name}"
    ]
  }

  any_restricted_site = anytrue([for site in var.sites : site.ip_restricted])
}

module "network" {
  source = "./modules/network"

  name               = var.project
  vpc_cidr           = var.vpc_cidr
  availability_zones = slice(data.aws_availability_zones.available.names, 0, var.availability_zone_count)
}

# ------------------------------------------------- Stateful tier: the API

module "api" {
  source   = "./modules/api_environment"
  for_each = var.api_environments

  name                  = "${var.project}-${each.key}"
  hostname              = "${each.value.subdomain}.${var.domain_name}"
  zone_id               = data.aws_route53_zone.this.zone_id
  certificate_arn       = aws_acm_certificate_validation.this.certificate_arn
  vpc_id                = module.network.vpc_id
  subnet_ids            = module.network.public_subnet_ids
  alb_security_group_id = module.network.alb_security_group_id
  alarm_topic_arn       = aws_sns_topic.alarms.arn
  ses_identity_arn      = aws_ses_domain_identity.this.arn
  ssh_cidrs             = var.ssh_cidrs
  backup_tag            = local.backup_tag

  instance_type       = each.value.instance_type
  root_volume_size    = each.value.root_volume_size
  key_name            = each.value.key_name
  idle_timeout        = each.value.idle_timeout
  health_check_path   = each.value.health_check_path
  log_retention_days  = each.value.log_retention_days
  full_monitoring     = each.value.full_monitoring
  deletion_protection = each.value.deletion_protection
}

module "database" {
  source = "./modules/database"

  name                      = "${var.project}-db"
  vpc_id                    = module.network.vpc_id
  subnet_ids                = module.network.isolated_subnet_ids
  client_security_group_ids = { for key, api in module.api : key => api.security_group_id }
  alarm_topic_arn           = aws_sns_topic.alarms.arn

  engine_version        = var.database.engine_version
  instance_class        = var.database.instance_class
  allocated_storage     = var.database.allocated_storage
  max_allocated_storage = var.database.max_allocated_storage
  multi_az              = var.database.multi_az
  backup_retention_days = var.database.backup_retention_days
  deletion_protection   = var.database.deletion_protection
  performance_insights  = var.database.performance_insights
}

# ------------------------------------------ Serverless tier: the frontends

module "ip_allowlist" {
  source = "./modules/ip_allowlist"
  count  = local.any_restricted_site ? 1 : 0

  name                  = var.project
  initial_allowed_cidrs = var.initial_allowed_cidrs
}

module "site" {
  source   = "./modules/serverless_site"
  for_each = var.sites

  name            = "${var.project}-${each.key}"
  hostnames       = local.site_hostnames[each.key]
  zone_id         = data.aws_route53_zone.this.zone_id
  certificate_arn = aws_acm_certificate_validation.this.certificate_arn
  alarm_topic_arn = aws_sns_topic.alarms.arn

  handler              = each.value.handler
  layers               = each.value.layers
  memory_size          = each.value.memory_size
  reserved_concurrency = each.value.reserved_concurrency
  environment_variables = merge({
    APP_ENV        = each.value.environment
    CANONICAL_HOST = local.site_hostnames[each.key][0]
  }, each.value.environment_variables)

  throttle                 = each.value.throttle
  throttle_alarm_threshold = each.value.throttle_alarm_threshold
  ip_restricted            = each.value.ip_restricted
  authorizer               = one(module.ip_allowlist[*])
  warm_up                  = each.value.warm_up
  log_retention_days       = each.value.log_retention_days
}
