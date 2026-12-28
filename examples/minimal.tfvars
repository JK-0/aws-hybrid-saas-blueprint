# The smallest useful setup: one API, one site, no deletion protection.
# Good for a trial, because terraform destroy removes everything.
project     = "orbit"
domain_name = "example.com"
alarm_email = "ops@example.com"

api_environments = {
  production = {
    subdomain           = "api"
    instance_type       = "t3.small"
    root_volume_size    = 20
    deletion_protection = false
  }
}

database = {
  instance_class       = "db.t4g.micro"
  allocated_storage    = 20
  deletion_protection  = false
  performance_insights = false
}

sites = {
  web = {
    subdomains           = ["app"]
    reserved_concurrency = -1 # New accounts have a low concurrency limit.
  }
}

monthly_budget_usd = 60
