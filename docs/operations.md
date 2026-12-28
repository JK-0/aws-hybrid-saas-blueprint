# Operations

- [Remote state](#remote-state)
- [Create the application databases](#create-the-application-databases)
- [Set the secrets](#set-the-secrets)
- [Deploy the API](#deploy-the-api)
- [Deploy a site](#deploy-a-site)
- [Change who can open staging](#change-who-can-open-staging)
- [Connect to a server](#connect-to-a-server)
- [Restore from backups](#restore-from-backups)
- [Remove everything](#remove-everything)
- [Troubleshooting](#troubleshooting)

Commands use the default project name, `hybrid-saas`.

## Remote state

By default the state is a local file. For a team, keep it in S3:

```bash
terraform -chdir=bootstrap init
terraform -chdir=bootstrap apply -var bucket_name=<unique-name>
cp backend.tf.example backend.tf    # set the bucket name
terraform init -migrate-state
```

## Create the application databases

Do this once per environment. The application must not use the `postgres` user, because RDS rotates its password.

1. Get the endpoint and admin secret: `terraform output database`.
2. Open a [session on a server](#connect-to-a-server) and install the client: `sudo apt-get install -y postgresql-client`.
3. Connect as `postgres` with the password from the secret, then run:

```sql
CREATE ROLE app_production LOGIN;
\password app_production
GRANT app_production TO postgres;
CREATE DATABASE app_production OWNER app_production;
REVOKE CONNECT ON DATABASE app_production FROM PUBLIC;
```

Repeat with `app_staging`. The `REVOKE` stops one environment's role from connecting to the other's database.

## Set the secrets

Terraform creates the secrets empty. The names are in `terraform output api` and `terraform output sites`.

```bash
aws secretsmanager put-secret-value \
  --secret-id hybrid-saas-production/app \
  --secret-string file://production.json
```

Delete the local file afterwards. On the server, the application finds the secret's name in `APP_SECRET_ID`. In a function, it is in `SITE_SECRET_ID`.

## Deploy the API

The server expects these executables in `/opt/app/bin`, owned by the `app` user:

| File | Purpose | Example |
|---|---|---|
| `web` | Serves HTTP on `127.0.0.1:8000`, and returns 200 on `/health/` | `exec /opt/app/venv/bin/uvicorn main:app --port 8000` |
| `deploy` | Takes a commit SHA and installs that version | Fetch the code, install dependencies, run migrations |
| `worker` | Optional background worker | `exec /opt/app/venv/bin/celery -A main worker` |
| `scheduler` | Optional scheduler | `exec /opt/app/venv/bin/celery -A main beat` |

`web` exists already as a placeholder. Install the others once, then enable the optional services with `sudo systemctl enable --now app-worker app-scheduler`. The deploy script restarts only `app-web`. If you use the worker or scheduler, add them to its `systemctl restart` command.

To deploy from GitHub Actions:

1. Set `github_repository` on the API environment and apply. If the account already has a GitHub OIDC provider, also set `create_github_oidc_provider = false`.
2. Copy [`examples/workflows/deploy-api.yml`](../examples/workflows/deploy-api.yml) and [`scripts/ssm-deploy.sh`](../scripts/ssm-deploy.sh) to the API repository.
3. Create the GitHub Environments and set the variables listed at the top of the workflow. The role ARNs are in `terraform output deploy_role_arns`.

The role can run any shell command as root on its server. Limit who can push to the deploy branch.

## Deploy a site

Set `github_repository` on the site, then use [`examples/workflows/deploy-site.yml`](../examples/workflows/deploy-site.yml) in the same way. The build must produce one of these:

- **A Lambda handler**, exported as `handler` from `index.mjs`. Nitro-based frameworks do this with their `aws-lambda` preset.
- **An HTTP server**, such as the Next.js standalone build, with the [AWS Lambda Web Adapter](https://github.com/awslabs/aws-lambda-web-adapter). Configure the site like this, with the layer ARN for your region from its documentation:

```hcl
app-prod = {
  subdomains = ["app"]
  handler    = "run.sh"
  layers     = ["<Lambda Web Adapter arm64 layer ARN>"]
  environment_variables = {
    AWS_LAMBDA_EXEC_WRAPPER = "/opt/bootstrap"
    PORT                    = "8080"
  }
}
```

Set the handler and layer in the same change as the first deploy, because the placeholder does not run with them.

The site should also redirect other hosts to `CANONICAL_HOST`, and send `X-Robots-Tag: noindex` when `APP_ENV` is not `production`. The [placeholder](../modules/serverless_site/placeholder/index.mjs) shows both.

## Change who can open staging

```bash
aws ssm put-parameter --overwrite --name /hybrid-saas/allowed-ips \
  --value "203.0.113.10/32,2001:db8:1234::/64"
```

This takes effect within about 6 minutes. No deploy is needed, and Terraform does not change the value back.

## Connect to a server

```bash
aws ssm start-session --target <instance_id>
```

The IDs are in `terraform output api`. The AWS CLI needs the Session Manager plugin.

## Restore from backups

- **Database**: restore to a point in time in the RDS console. This creates a new instance, so update the host in the application secrets.
- **Server**: create a volume from the latest snapshot and attach it to a new instance. To start clean instead, run `terraform apply -replace='module.api["production"].aws_instance.this'` and deploy again. That deletes the current disk. Turn `deletion_protection` off first.
- **Uploaded files**: the bucket keeps old versions for 30 days.

Practise a restore before you need one.

## Remove everything

Set `deletion_protection = false` on every API environment and on the database, run `terraform apply`, then `terraform destroy`. With protection off, the destroy also deletes uploaded files and takes no final database snapshot.

## Troubleshooting

| Symptom | Check |
|---|---|
| The certificate stays pending | The domain's registrar must point to the name servers of this hosted zone |
| The load balancer returns 502 or 503 | On the server: `systemctl status app-web nginx` and `/var/log/app/app.log`. For a new server, also `/var/log/cloud-init-output.log` |
| A restricted site returns 403 | Your address is missing from the allowlist, or the cached answer has not expired. Check for an IPv6 address too |
| A site returns 500 after the first deploy | The function's handler or layer does not match the bundle |
| GitHub cannot assume the role | The job must set `environment:` and `id-token: write`. If your organisation uses immutable OIDC subjects, the subject in the role's trust policy must match that format |
| The server is not listed in Systems Manager | It needs outbound HTTPS and its instance role. Restart the SSM agent after changing the role |
