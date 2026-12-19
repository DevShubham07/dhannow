#!/usr/bin/env bash
# Bring up DhanNow staging from your own machine with an AWS CLI profile (infra/STAGING.md).
#
#   AWS_PROFILE=dhannow-staging bash infra/scripts/staging_up.sh
#
# Needs: aws CLI v2, terraform >= 1.6, python3, openssl, run from the repo root (Git Bash or WSL on
# Windows). Safe to re-run: every step skips what already exists. It asks before it creates anything
# billable and before the full apply, and prints every DNS record to add at Cloudflare.
#
#   1. checks the profile's account and asks you to confirm it
#   2. writes envs/staging/terraform.tfvars and backend.hcl (both gitignored) if missing
#   3. creates the state bucket                    (bootstrap_env.sh state)
#   4. creates the ACM certificates and SES identity first and prints their DNS records
#   5. waits while you add them at Cloudflare (DNS only), then applies everything else
#   6. writes the generated secrets               (bootstrap_env.sh secrets)
#   7. prints the remaining records, the GitHub environment variables and the missing SSM values
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
tfdir="$root/infra/terraform/envs/staging"
export AWS_REGION="${AWS_REGION:-ap-south-1}"
tf() { terraform -chdir="$tfdir" "$@"; }
ask() { local a; read -r -p "$1 [y/N] " a; [[ "$a" =~ ^[Yy]$ ]]; }
say() { printf '\n== %s\n' "$*"; }

say "1/7 Checking tools and the AWS account"
for t in aws terraform python3 openssl; do command -v "$t" >/dev/null || { echo "missing: $t" >&2; exit 1; }; done
account="$(aws sts get-caller-identity --query Account --output text)"
arn="$(aws sts get-caller-identity --query Arn --output text)"
echo "profile ${AWS_PROFILE:-<default>} -> account $account as $arn, region $AWS_REGION"
ask "Create DhanNow STAGING in account $account?" || { echo "stopped"; exit 1; }

say "2/7 terraform.tfvars and backend.hcl"
if [ ! -f "$tfdir/terraform.tfvars" ]; then
  read -r -p "Email for staging alarms: " alarm
  [ -n "$alarm" ] || { echo "an alarm email is required" >&2; exit 1; }
  oidc_exists=false
  aws iam get-open-id-connect-provider --open-id-connect-provider-arn \
    "arn:aws:iam::$account:oidc-provider/token.actions.githubusercontent.com" >/dev/null 2>&1 && oidc_exists=true
  {
    echo "allowed_account_ids = [\"$account\"]"
    echo "github_repository   = \"DevShubham07/dhannow\""
    if $oidc_exists; then
      echo "create_github_oidc_provider = false"
      echo "github_oidc_provider_arn    = \"arn:aws:iam::$account:oidc-provider/token.actions.githubusercontent.com\""
    else
      echo "create_github_oidc_provider = true"
    fi
    echo "site_domain        = \"staging.dhannow.com\""
    echo "api_domain         = \"api.staging.dhannow.com\""
    echo "staff_domain       = \"staff.staging.dhannow.com\""
    echo "staff_cname_target = \"cname.vercel-dns.com\""
    echo "route53_zone_id    = \"\"   # DNS is at Cloudflare"
    echo "create_ses_identity = true"
    echo "google_service_account_ssm_name = \"\""
    echo "alarm_emails       = [\"$alarm\"]"
    echo "db_instance_class  = \"db.t4g.micro\""
  } > "$tfdir/terraform.tfvars"
  echo "wrote $tfdir/terraform.tfvars"
else
  echo "keeping existing terraform.tfvars"
  grep -q "\"$account\"" "$tfdir/terraform.tfvars" || { echo "terraform.tfvars names another account" >&2; exit 1; }
fi

say "3/7 State bucket"
bash "$here/bootstrap_env.sh" state staging >/dev/null
cat > "$tfdir/backend.hcl" <<EOF
bucket       = "dhannow-tfstate-staging-$account"
key          = "dhannow/staging/terraform.tfstate"
region       = "$AWS_REGION"
encrypt      = true
use_lockfile = true
EOF
echo "state bucket dhannow-tfstate-staging-$account ready"
tf init -input=false -backend-config=backend.hcl >/dev/null
echo "terraform initialised"

say "4/7 Certificates and mail identity first (no cost)"
tf apply -input=false -auto-approve \
  -target=module.stack.aws_acm_certificate.api \
  -target=module.stack.aws_acm_certificate.site \
  -target='module.stack.aws_sesv2_email_identity.domain' >/dev/null
tf show -json > "$tfdir/.state.json"
python3 - "$tfdir/.state.json" <<'PY'
import json, sys
state = json.load(open(sys.argv[1]))
rows = []
def walk(mod):
    for r in mod.get("resources", []):
        v = r.get("values", {})
        if r["type"] == "aws_acm_certificate":
            for o in v.get("domain_validation_options", []):
                rows.append((o["resource_record_name"].rstrip("."), "CNAME", o["resource_record_value"].rstrip("."), "certificate check"))
        if r["type"] == "aws_sesv2_email_identity":
            for t in (v.get("dkim_signing_attributes") or [{}])[0].get("tokens", []):
                rows.append((f"{t}._domainkey.dhannow.com", "CNAME", f"{t}.dkim.amazonses.com", "mail signing"))
    for c in mod.get("child_modules", []):
        walk(c)
walk(state.get("values", {}).get("root_module", {}))
seen = set()
print("\nAdd these at Cloudflare -> dhannow.com -> DNS -> Records, each set to DNS only (grey cloud):\n")
for name, typ, value, why in rows:
    if (name, value) in seen: continue
    seen.add((name, value))
    print(f"  {typ:6} {name}\n         -> {value}   ({why})")
PY
rm -f "$tfdir/.state.json"
echo
read -r -p "Press Enter once the records are added (the apply below waits for the certificates)... " _

say "5/7 Plan and apply the stack (about 25 minutes; RDS and CloudFront are the slow parts)"
tf plan -input=false -out=staging.tfplan | tail -5
ask "Apply this plan? It creates billed resources (about \$115/month)." || { echo "stopped before apply"; exit 1; }
tf apply -input=false staging.tfplan
rm -f "$tfdir/staging.tfplan"

say "6/7 Generated secrets"
bash "$here/bootstrap_env.sh" secrets staging | sed -n '/^created\|^kept/p'

say "7/7 Next"
echo "Add these records at Cloudflare too (DNS only):"
tf output -json dns_records_to_create | python3 -c '
import json, sys
d = json.load(sys.stdin)
rows = [(d["api"]["name"], d["api"]["value"], "")]
rows += [(s["name"], s["value"], "") for s in d["site"]]
rows.append((d["staff"]["name"], d["staff"]["value"], "   (Vercel)"))
for name, value, note in rows:
    print("  CNAME  %s  ->  %s%s" % (name, value, note))'
echo
echo "GitHub -> Settings -> Environments -> staging -> Variables:"
tf output -json github_environment_variables | python3 -c 'import json,sys; [print(f"  {k} = {v if isinstance(v,str) else json.dumps(v)}") for k,v in json.load(sys.stdin).items()]'
echo
echo "Confirm the alarm subscription email from AWS Notifications."
echo "SSM values still to fill (provider sandbox keys, lender details; see infra/ENV.md):"
bash "$here/ssm_check.sh" staging || true
echo
echo "Then run deploy-backend and deploy-site for staging (infra/STAGING.md step 6)."
