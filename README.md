# AWS hybrid SaaS blueprint

[![CI](https://github.com/JK-0/aws-hybrid-saas-blueprint/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/JK-0/aws-hybrid-saas-blueprint/actions/workflows/ci.yml)
[![Terraform 1.10+](https://img.shields.io/badge/Terraform-1.10%2B-844FBA?logo=terraform&logoColor=white)](versions.tf)
[![AWS provider 6.x](https://img.shields.io/badge/AWS_provider-6.x-FF9900)](versions.tf)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue)](LICENSE)

[Architecture](docs/architecture.md) · [Operations](docs/operations.md) · [Examples](examples/)

Terraform for a small SaaS product on AWS. The API runs on a server, because it needs WebSockets, background jobs and requests that last minutes. The websites run on Lambda, because their traffic comes and goes. Production and staging come from the same code.

![Architecture diagram](docs/images/architecture.svg)

I designed this architecture for a real project, where it runs in production. This repository is a generalised version: all names, domains and addresses are examples.

## What you get

| Area | Resources |
|---|---|
| **API**, per environment | Load balancer with TLS 1.3, EC2 server (nginx, app, worker, scheduler, Redis), fixed outbound IP, private S3 bucket |
| **Websites**, per site | API Gateway HTTP API, Lambda, custom domains, throttling, a cap on concurrency, optional warm-up |
| **Database** | One private PostgreSQL instance with encryption, forced TLS, automated backups and a rotating admin password |
| **Staging access** | IP allowlist that you edit in SSM, without a deploy |
| **Deploys** | GitHub Actions roles through OIDC, so GitHub stores no AWS keys |
| **Operations** | Logs, alarms by email, an uptime check from outside AWS, daily disk snapshots, a monthly budget |
| **Domain** | One certificate for the domain and its subdomains, DNS records, SES with DKIM |

## Is it right for your project?

**It fits** products with one stateful backend and one or more web frontends, a small team, and steady but modest traffic:

- **Marketplaces and job platforms**: search, messaging, notifications, scheduled matching jobs.
- **B2B SaaS and internal tools**: an API, an admin app and a marketing site under one domain.
- **AI-assisted products**: model calls that stream or run for minutes, beyond API Gateway's 30-second limit.
- **Booking, e-learning and community apps**: WebSockets, email and file uploads.
- **Agencies and startups** that want separate staging and production without running Kubernetes.

It suits Django, FastAPI, Rails, Laravel, Node.js or similar on the API side, and Next.js, Nuxt, TanStack Start, SvelteKit or Remix for the sites.

**Choose something else** when you need:

| Need | Better fit |
|---|---|
| An API that survives losing a server or zone without downtime | ECS Fargate or an Auto Scaling group, with managed Redis |
| Many independently deployed services | ECS or EKS |
| Low latency for users worldwide, or a WAF on the sites | CloudFront in front of the sites |
| Only short, stateless requests | Lambda for the API too, with no server |
| Strict separation of production data | A separate database, or a separate AWS account, for each environment |

## Quick start

You need Terraform 1.10 or later, AWS credentials, and a domain with a public Route 53 hosted zone in the account.

```bash
cp examples/minimal.tfvars terraform.tfvars   # then set domain_name and alarm_email
terraform init
terraform plan
terraform apply
```

After the apply:

1. Confirm the SNS subscription emails, or no alarm reaches you.
2. Open the URLs from `terraform output`. A placeholder answers until you deploy your code.
3. Follow [Operations](docs/operations.md) to create the application database, fill the secrets and set up deploys.

`examples/minimal.tfvars` has deletion protection off, so `terraform destroy` removes everything. [`examples/complete.tfvars`](examples/complete.tfvars) shows two environments, four sites and deploy roles. For a shared state file, see [Remote state](docs/operations.md#remote-state).

> **This creates billable resources.** See the estimate below.

## Cost

Rough monthly cost of the default settings in `eu-west-3`, on demand and with light traffic. Check current prices in the [AWS Pricing Calculator](https://calculator.aws/).

| Item | USD per month |
|---|---|
| 2 × EC2 `t3.large` and 50 GB disks | 150 |
| 2 × load balancer | 40 |
| RDS `db.t4g.medium`, 50 GB, single zone | 60 |
| 6 public IPv4 addresses | 22 |
| Logs, alarms, secrets, snapshots, uptime check | 15 |
| 4 serverless sites | under 5 |
| **Total** | **about 290** |

The servers are most of the bill. The sites cost almost nothing when idle, which is the reason for the split.

## Layout

```
├── main.tf            Wires the modules together
├── domain.tf          Certificate, SES and their DNS records
├── cicd.tf            GitHub deploy roles
├── monitoring.tf      Alert topics, uptime check, budget
├── backups.tf         Daily disk snapshots
├── modules/
│   ├── network/             VPC, subnets, load balancer security group
│   ├── api_environment/     Load balancer, server, bucket, secret, alarms
│   ├── database/            PostgreSQL
│   ├── serverless_site/     API Gateway, Lambda, domains, alarms
│   ├── ip_allowlist/        Lambda authorizer and its SSM parameter
│   └── github_deploy_role/  OIDC role for one GitHub Environment
├── bootstrap/         Creates the remote state bucket
├── examples/          Variable files and deploy workflows
├── scripts/           Deploy to a server through Systems Manager
└── tests/             Terraform and authorizer tests
```

Every setting is described in [variables.tf](variables.tf).

## Tests

```bash
terraform init && terraform test
node --test tests/authorizer.test.mjs   # Node.js 22.15 or later
```

The Terraform tests plan the whole stack against mocked AWS providers, so they need no account and create nothing.

## License

[MIT](LICENSE)
