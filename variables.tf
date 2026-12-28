variable "project" {
  description = "Short project name. Prefixes every resource and is the value of the project tag."
  type        = string
  default     = "hybrid-saas"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,19}$", var.project))
    error_message = "Use 2 to 20 lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "region" {
  description = "AWS region for everything except the uptime alarm."
  type        = string
  default     = "eu-west-3"
}

variable "domain_name" {
  description = "Domain with an existing public Route 53 hosted zone in this account."
  type        = string
}

variable "alarm_email" {
  description = "Address that receives alarms and budget alerts. AWS sends a confirmation link first."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block of the VPC."
  type        = string
  default     = "10.20.0.0/16"
}

variable "availability_zone_count" {
  description = "Number of availability zones to spread subnets over."
  type        = number
  default     = 2
}

variable "ssh_cidrs" {
  description = "IPv4 ranges allowed to SSH to the API servers. Empty (recommended) means Session Manager only."
  type        = list(string)
  default     = []

  validation {
    condition     = !contains(var.ssh_cidrs, "0.0.0.0/0")
    error_message = "Do not open SSH to the internet. Use Session Manager or a specific address."
  }
}

variable "api_environments" {
  description = "API environments, keyed by name. Each gets its own ALB, server, bucket, secret and hostname."
  type = map(object({
    subdomain           = string
    instance_type       = optional(string, "t3.large")
    root_volume_size    = optional(number, 50)
    key_name            = optional(string)
    idle_timeout        = optional(number, 300)
    health_check_path   = optional(string, "/health/")
    log_retention_days  = optional(number, 14)
    full_monitoring     = optional(bool, false)
    uptime_check        = optional(bool, false)
    deletion_protection = optional(bool, true)
    github_repository   = optional(string)
  }))
  default = {
    production = {
      subdomain          = "api"
      log_retention_days = 30
      full_monitoring    = true
      uptime_check       = true
    }
    staging = {
      subdomain = "test-api"
    }
  }

  validation {
    condition     = length(var.api_environments) > 0
    error_message = "Define at least one API environment."
  }
}

variable "database" {
  description = "The PostgreSQL instance shared by the API environments."
  type = object({
    engine_version        = optional(string, "18")
    instance_class        = optional(string, "db.t4g.medium")
    allocated_storage     = optional(number, 50)
    max_allocated_storage = optional(number, 500)
    multi_az              = optional(bool, false)
    backup_retention_days = optional(number, 7)
    deletion_protection   = optional(bool, true)
    performance_insights  = optional(bool, true)
  })
  default = {}
}

variable "sites" {
  description = "Serverless SSR sites, keyed by name. In subdomains, \"@\" is the bare domain."
  type = map(object({
    subdomains               = list(string)
    environment              = optional(string, "production")
    handler                  = optional(string, "index.handler")
    layers                   = optional(list(string), [])
    environment_variables    = optional(map(string), {})
    memory_size              = optional(number, 1024)
    reserved_concurrency     = optional(number, 50)
    throttle                 = optional(object({ rate = number, burst = number }), { rate = 100, burst = 200 })
    throttle_alarm_threshold = optional(number, 1)
    ip_restricted            = optional(bool, false)
    warm_up                  = optional(bool, false)
    log_retention_days       = optional(number, 14)
    github_repository        = optional(string)
  }))
  default = {
    marketing-prod = {
      subdomains = ["@", "www"]
      warm_up    = true
    }
    marketing-staging = {
      subdomains               = ["test"]
      environment              = "staging"
      reserved_concurrency     = 20
      throttle_alarm_threshold = 5
      ip_restricted            = true
    }
    app-prod = {
      subdomains = ["app"]
      warm_up    = true
    }
    app-staging = {
      subdomains               = ["test-app"]
      environment              = "staging"
      reserved_concurrency     = 20
      throttle_alarm_threshold = 5
      ip_restricted            = true
    }
  }

  validation {
    condition     = alltrue([for site in var.sites : length(site.subdomains) > 0])
    error_message = "Every site needs at least one subdomain. The first one is the canonical host."
  }

  validation {
    condition     = alltrue(flatten([for site in var.sites : [for sub in site.subdomains : !strcontains(sub, ".")]]))
    error_message = "Use one level only (\"test-app\", not \"test.app\"): the wildcard certificate does not cover deeper names."
  }
}

variable "initial_allowed_cidrs" {
  description = "Addresses that may open ip_restricted sites. Used once; later changes are made in SSM."
  type        = list(string)
  default     = ["192.0.2.1/32"] # Documentation address: blocks everyone until you change it.
}

variable "create_github_oidc_provider" {
  description = "Create the GitHub OIDC provider. Set to false if the account already has one (only one is allowed)."
  type        = bool
  default     = true
}

variable "monthly_budget_usd" {
  description = "Budget for resources with this project's tag. 0 turns it off."
  type        = number
  default     = 400
}
