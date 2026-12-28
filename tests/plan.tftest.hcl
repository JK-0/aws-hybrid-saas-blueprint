# Plans the stack against mocked providers: no AWS account or credentials needed.

mock_provider "aws" {
  source = "./tests/mocks"
}

mock_provider "aws" {
  alias  = "us_east_1"
  source = "./tests/mocks"
}

# SES issues the DKIM tokens. Mocks leave them empty during a plan.
override_resource {
  target          = aws_ses_domain_dkim.this
  override_during = plan
  values          = { dkim_tokens = ["token1", "token2", "token3"] }
}

variables {
  domain_name = "example.com"
  alarm_email = "ops@example.com"
}

run "defaults" {
  command = plan

  assert {
    condition     = length(module.api) == 2 && length(module.site) == 4
    error_message = "The defaults should create 2 API environments and 4 sites."
  }

  assert {
    condition     = output.sites["marketing-prod"].urls == ["https://example.com", "https://www.example.com"]
    error_message = "\"@\" should map to the bare domain."
  }

  assert {
    condition     = output.api["staging"].url == "https://test-api.example.com"
    error_message = "Wrong staging API URL."
  }

  assert {
    condition     = length(module.ip_allowlist) == 1
    error_message = "Restricted sites need the shared authorizer."
  }

  assert {
    condition     = length(module.api_deploy_role) + length(module.site_deploy_role) == 0
    error_message = "No deploy role should exist without a repository."
  }
}

run "public_sites_need_no_authorizer" {
  command = plan

  variables {
    sites = { web = { subdomains = ["app"] } }
  }

  assert {
    condition     = length(module.ip_allowlist) == 0
    error_message = "The authorizer should not exist when no site is restricted."
  }
}

run "deploy_roles_follow_repositories" {
  command = plan

  variables {
    api_environments = {
      production = { subdomain = "api", github_repository = "example-org/api" }
      staging    = { subdomain = "test-api" }
    }
  }

  assert {
    condition     = keys(module.api_deploy_role) == ["production"]
    error_message = "Only environments with a repository should get a deploy role."
  }
}
