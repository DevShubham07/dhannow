# Staging on AWS: first deploy

Staging runs in its **own AWS account** (not the account that holds other stacks), in Mumbai (`ap-south-1`). DNS for `dhannow.com` stays at **Cloudflare**, so Terraform prints the records and you add them there. Every value and SSM name is in `infra/ENV.md`; the full go-live list is `docs/GO_LIVE.md`.

Approximate cost with `db.t4g.micro`: about $115 a month (NAT gateway ~$40, load balancer ~$20, one 1 vCPU / 2 GB Fargate task ~$36, Postgres ~$15, the rest small). Set `db_instance_class = "db.t4g.medium"` (about +$50) for the k6 load test only.

## Quick path: one script

With an AWS CLI profile for the staging account (`aws configure sso --profile dhannow-staging`, or `aws configure --profile dhannow-staging` with a key you delete afterwards), steps 2 to 5 below are one command from the repo root (Git Bash or WSL on Windows):

```
AWS_PROFILE=dhannow-staging bash infra/scripts/staging_up.sh
```

It confirms the account, writes `terraform.tfvars` and `backend.hcl`, creates the state bucket, creates the certificates first and prints their Cloudflare records, waits for you, asks before the billed apply, writes the generated secrets, and prints the remaining records, GitHub variables and missing SSM values. Other accounts keep their own profiles; nothing here changes your default profile.

## 1. Account and access

1. Create the account (AWS Organizations "Add an AWS account", or a new sign-up). Turn on MFA for the root user and stop using it.
2. Create an admin role or IAM Identity Center user for yourself, and a budget alert (for example $150/month).
3. Run everything below with credentials for **this** account: `aws sts get-caller-identity` must show its id.

## 2. Remote state

```
bash infra/scripts/bootstrap_env.sh state staging
```

Save the printed lines as `infra/terraform/envs/staging/backend.hcl` (gitignored), then:

```
terraform -chdir=infra/terraform/envs/staging init -backend-config=backend.hcl
```

## 3. Variables

Copy `envs/staging/terraform.tfvars.example` to `terraform.tfvars` (gitignored) and set:

| Variable | Value |
|---|---|
| `allowed_account_ids` | `["<the new account id>"]` |
| `github_repository` | `DevShubham07/dhannow` |
| `create_github_oidc_provider` | `true` (first stack in the account) |
| `route53_zone_id` | `""` (DNS is at Cloudflare) |
| `staff_cname_target` | the Vercel target, usually `cname.vercel-dns.com` |
| `alarm_emails` | the address that should get alarms |

## 4. Apply

```
terraform -chdir=infra/terraform/envs/staging plan -out staging.tfplan
terraform -chdir=infra/terraform/envs/staging apply staging.tfplan
```

The apply waits on the ACM certificates. In another terminal, print the records:

```
terraform -chdir=infra/terraform/envs/staging output -json dns_records_to_create
```

Add them at Cloudflare (DNS → Records). Set every one to **DNS only (grey cloud)**:

| Record | Why DNS only |
|---|---|
| ACM validation CNAMEs | ACM must see the CNAME itself |
| `api.staging` → load balancer | The ALB carries its own ACM certificate; a Cloudflare proxy in front breaks the health check and adds a second TLS hop |
| `staging` → CloudFront | CloudFront serves the ACM certificate; proxying CloudFront through Cloudflare is not supported well |
| `staff.staging` → Vercel | Vercel issues its own certificate and expects DNS only |
| SES DKIM CNAMEs | Mail providers read them directly |

Confirm the SNS alarm subscription email.

## 5. Secrets that are generated, not supplied

```
bash infra/scripts/bootstrap_env.sh secrets staging
```

This writes the auth secret, MFA key, PII data key and first-admin email and password as SecureStrings under the stack's app key. It never overwrites a parameter that already exists.

Then fill the provider parameters from `infra/ENV.md` (staging can use the providers' sandbox credentials) and run until it reports 0 missing:

```
bash infra/scripts/ssm_check.sh staging
```

## 6. GitHub and the first deploy

1. Create the GitHub environment `staging` and add the variables from `terraform output github_environment_variables`.
2. Run **deploy-backend** with `environment: staging`. It builds the image, runs the Flyway migration task, rolls ECS and checks `/actuator/health`. The log line `Bootstrap admin admin@dhannow.com credentialed` means the first admin exists.
3. Deploy the staff console to Vercel at `staff.staging.dhannow.com` (root `web/`, region `bom1`, env from `infra/ENV.md` §3, `AUTH_SECRET` equal to the SSM `navix/auth/secret`, `BACKEND_BASE_URL=https://api.staging.dhannow.com`).
4. Run **deploy-site** with `environment: staging`.

## 7. First admin sign-in

1. Read the password once: `aws ssm get-parameter --with-decryption --name /dhannow/staging/navix/bootstrap/admin-password --query Parameter.Value --output text`.
2. Sign in at `https://staff.staging.dhannow.com/staff/login` and enrol an authenticator app.
3. Invite the team from **Admin → Staff** (at least three people for maker-checker).
4. Delete both `/dhannow/staging/navix/bootstrap/*` parameters and redeploy.
