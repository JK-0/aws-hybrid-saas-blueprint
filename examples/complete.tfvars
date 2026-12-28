# Production and staging, two sites, and GitHub deploy roles.
project     = "orbit"
region      = "eu-west-3"
domain_name = "example.com"
alarm_email = "ops@example.com"

initial_allowed_cidrs = ["203.0.113.10/32", "2001:db8:1234::/64"]

api_environments = {
  production = {
    subdomain          = "api"
    instance_type      = "t3.xlarge"
    log_retention_days = 30
    full_monitoring    = true
    uptime_check       = true
    github_repository  = "example-org/orbit-api"
  }
  staging = {
    subdomain         = "test-api"
    github_repository = "example-org/orbit-api"
  }
}

database = {
  instance_class = "db.m6g.large"
  multi_az       = true
}

sites = {
  # A framework with a native Lambda build (Nitro, TanStack Start, Remix, ...).
  marketing-prod = {
    subdomains        = ["@", "www"]
    warm_up           = true
    github_repository = "example-org/orbit-marketing"
  }
  marketing-staging = {
    subdomains               = ["test"]
    environment              = "staging"
    reserved_concurrency     = 20
    throttle_alarm_threshold = 5
    ip_restricted            = true
    github_repository        = "example-org/orbit-marketing"
  }
  app-prod = {
    subdomains        = ["app"]
    warm_up           = true
    github_repository = "example-org/orbit-app"
  }
  app-staging = {
    subdomains               = ["test-app"]
    environment              = "staging"
    reserved_concurrency     = 20
    throttle_alarm_threshold = 5
    ip_restricted            = true
    github_repository        = "example-org/orbit-app"
  }
}
