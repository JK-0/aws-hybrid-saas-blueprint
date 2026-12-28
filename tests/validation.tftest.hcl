# Unsafe input is rejected. Uses mocked providers: no AWS account or credentials needed.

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

run "rejects_ssh_from_the_internet" {
  command = plan

  variables {
    ssh_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.ssh_cidrs]
}

run "rejects_nested_subdomains" {
  command = plan

  variables {
    sites = { web = { subdomains = ["test.app"] } }
  }

  expect_failures = [var.sites]
}
