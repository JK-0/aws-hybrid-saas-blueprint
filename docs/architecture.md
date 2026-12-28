# Architecture

- [Two tiers](#two-tiers)
- [Request paths](#request-paths)
- [Network](#network)
- [Deploys](#deploys)
- [Design decisions](#design-decisions)
- [Security](#security)
- [Monitoring](#monitoring)
- [Known limits](#known-limits)

## Two tiers

![Architecture diagram](images/architecture.svg)

| | Stateful tier (API) | Serverless tier (sites) |
|---|---|---|
| Runs | WebSockets, long requests, workers, scheduler | Server-side rendering and static assets |
| On | EC2 behind an Application Load Balancer | Lambda behind an API Gateway HTTP API |
| Scales by | Changing the instance type | Itself, from zero up to a cap |
| Cost when idle | Full price | Close to zero |
| Longest request | 5 minutes (`idle_timeout`) | 15 seconds |

The sites are outside the VPC and call the API over its public URL, as any other client does.

## Request paths

```mermaid
sequenceDiagram
    autonumber
    actor U as Browser
    participant G as API Gateway
    participant A as IP allowlist
    participant L as Lambda (SSR)
    participant B as Load balancer
    participant S as API server
    participant D as PostgreSQL

    U->>G: GET https://app.example.com
    opt Restricted site (staging)
        G->>A: Source IP
        A-->>G: Allow or deny (cached up to 5 min)
    end
    G->>L: Invoke
    L-->>U: Rendered HTML
    U->>B: GET https://api.example.com
    B->>S: HTTP :80
    S->>D: SQL over TLS
    D-->>S: Rows
    S-->>U: JSON
```

## Network

```mermaid
flowchart LR
    I((Internet)) -->|80, 443| ALB[Load balancer group]
    ALB -->|80| P[Production server group]
    ALB -->|80| T[Staging server group]
    P -->|5432| DB[(Database group)]
    T -->|5432| DB
    SM[Session Manager] -.->|no inbound port| P
    SM -.-> T
```

- Each role has its own security group. Rules refer to groups, not addresses.
- The servers are in public subnets but accept traffic only from the load balancer. SSH is closed unless you set `ssh_cidrs`, and `0.0.0.0/0` is rejected.
- The database subnets have no route to the internet.
- The default security group is emptied, so a resource launched without a group gets no access.

## Deploys

```mermaid
flowchart LR
    C[Push] --> GH[GitHub Actions job<br/>in an Environment]
    GH -->|OIDC token| R[IAM role for that Environment]
    R -->|update function code| L[Lambda]
    R -->|SSM command| E[API server]
    E --> H{Health check<br/>through the ALB}
```

A role trusts one repository and one GitHub Environment. It can update one function, or run commands on one server. To require approval for production, add required reviewers to the `production` Environment in GitHub.

Terraform owns the infrastructure and the pipelines own the code. Terraform therefore ignores changes to the function code and to a running server's bootstrap script.

## Design decisions

| Decision | Why | Trade-off |
|---|---|---|
| **EC2 for the API** | WebSockets, multi-minute AI requests, a worker and a scheduler fit on one server and are easy to operate | A single server is a single point of failure |
| **HTTP API and Lambda for the sites** | No fixed cost, and regional certificates | No edge cache and no AWS WAF |
| **Lambda serves static files too** | Nothing else to deploy. Hashed files are cached by browsers for a year | First visits invoke the function many times; responses are limited to 6 MB |
| **No NAT gateway** | It would add a fixed cost of roughly $35 a month per zone. Security groups already block inbound traffic | Servers have public addresses |
| **One database instance, separate databases** | Halves the largest fixed cost after the servers | Heavy staging load can slow production |
| **Redis on the server** | No extra cost, and the queue is next to its worker | Queue contents are lost with the server |
| **nginx keep-alive 10 seconds above the ALB idle timeout** | If nginx closes a connection the ALB is about to reuse, users get random 502 errors | None. Both values come from `idle_timeout` |
| **Reserved concurrency on each function** | A traffic spike can't cause an unlimited bill, and staging can't starve production | Requests over the cap are throttled, which raises an alarm |

## Security

- **Credentials**: servers and functions use IAM roles, and GitHub uses OIDC. No long-lived AWS keys exist.
- **Secrets**: Terraform creates empty secrets and you set the values outside it, so they never enter the state file. RDS creates and rotates the admin password.
- **Least privilege**: a server can read its own secret and bucket, and send email from the domain. Nothing more, apart from the AWS policies for Session Manager and the CloudWatch agent.
- **Encryption**: disks and the database are encrypted, S3 encrypts by default, and PostgreSQL refuses connections without TLS.
- **Servers**: IMDSv2 is required. nginx drops requests that have an unknown `Host` header, except health checks.
- **Staging sites**: if the allowlist can't be read, the request is refused.

The staging **API** is public: the allowlist covers only the sites. Protect it with your application's own authentication.

## Monitoring

| Source | Alarms |
|---|---|
| API, every environment | No healthy server |
| API, with `full_monitoring` | 5xx, p95 latency, CPU, memory, disk, error lines in the log |
| API, with `uptime_check` | No answer from outside AWS |
| Database | CPU, free storage |
| Each site | 5xx, p95 latency, function errors, throttles |

Alarms go to an SNS topic and send an email when they start and when they clear. The uptime alarm has its own topic in `us-east-1`, the only region where Route 53 publishes health check metrics.

## Known limits

- **Server failure means downtime.** To remove this limit, move Redis to ElastiCache, then run the server in an Auto Scaling group.
- **Single-zone database by default.** Set `database.multi_az = true` for production workloads that need failover.
- **Function secrets**: the site receives the secret's name in `SITE_SECRET_ID` and reads the value itself at startup.
- **New AWS accounts** often have a low Lambda concurrency limit, and reserving capacity then fails. Use `reserved_concurrency = -1` or request a higher limit.
- **SES starts in the sandbox**, which sends only to verified addresses. Request production access before launch.
