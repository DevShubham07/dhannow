#!/usr/bin/env bash
# One-time setup for a DhanNow environment in its own AWS account (docs/GO_LIVE.md D, infra/ENV.md).
#
#   bash infra/scripts/bootstrap_env.sh state   staging   # before the first terraform init
#   bash infra/scripts/bootstrap_env.sh secrets staging   # after the first terraform apply
#
# `state` creates the remote-state bucket: private, versioned, encrypted, TLS-only.
# `secrets` writes the values that are generated rather than supplied, as SecureStrings under the
# stack's app KMS key. It never overwrites a parameter that already exists: re-running is safe, and
# the PII data key in particular must never be replaced (no re-encryption job exists).
# No value is printed. Read one back with:
#   aws ssm get-parameter --with-decryption --name /dhannow/<env>/navix/auth/secret --query Parameter.Value --output text
set -euo pipefail

cmd="${1:?usage: bootstrap_env.sh state|secrets staging|prod}"
env="${2:?usage: bootstrap_env.sh state|secrets staging|prod}"
case "$env" in staging|prod) ;; *) echo "env must be staging or prod" >&2; exit 2 ;; esac
region="${AWS_REGION:-ap-south-1}"
account="$(aws sts get-caller-identity --query Account --output text)"
prefix="/dhannow/$env/"
echo "account $account, region $region, environment $env"

state() {
  local bucket="dhannow-tfstate-$env-$account"
  if aws s3api head-bucket --bucket "$bucket" 2>/dev/null; then
    echo "state bucket $bucket already exists"
  else
    aws s3api create-bucket --bucket "$bucket" --region "$region" \
      --create-bucket-configuration LocationConstraint="$region" >/dev/null
    echo "created $bucket"
  fi
  aws s3api put-public-access-block --bucket "$bucket" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws s3api put-bucket-versioning --bucket "$bucket" --versioning-configuration Status=Enabled
  aws s3api put-bucket-encryption --bucket "$bucket" --server-side-encryption-configuration \
    '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"},"BucketKeyEnabled":true}]}'
  aws s3api put-bucket-policy --bucket "$bucket" --policy "$(cat <<JSON
{"Version":"2012-10-17","Statement":[{"Sid":"TlsOnly","Effect":"Deny","Principal":"*","Action":"s3:*",
 "Resource":["arn:aws:s3:::$bucket","arn:aws:s3:::$bucket/*"],"Condition":{"Bool":{"aws:SecureTransport":"false"}}}]}
JSON
)"
  cat <<EOF

Put this in infra/terraform/envs/$env/backend.hcl (gitignored, holds the account id), then run
  terraform -chdir=infra/terraform/envs/$env init -backend-config=backend.hcl

bucket       = "$bucket"
key          = "dhannow/$env/terraform.tfstate"
region       = "$region"
encrypt      = true
use_lockfile = true
EOF
}

exists() { aws ssm get-parameter --name "$1" >/dev/null 2>&1; }

put_secret() { # name value
  local name="$prefix$1"
  if exists "$name"; then echo "kept     $name (already set)"; return; fi
  aws ssm put-parameter --name "$name" --type SecureString --key-id "alias/dhannow-$env-app" \
    --value "$2" >/dev/null
  echo "created  $name"
}

put_plain() { # name value
  local name="$prefix$1"
  if exists "$name"; then echo "kept     $name (already set)"; return; fi
  aws ssm put-parameter --name "$name" --type String --value "$2" >/dev/null
  echo "created  $name"
}

# PasswordPolicy: 6-10 characters with a letter, a digit and a symbol.
admin_password() {
  local body; body="$(openssl rand -base64 12 | tr -dc 'A-Za-z0-9' | head -c 6)"
  printf 'Dn7!%s' "$body"
}

secrets() {
  aws kms describe-key --key-id "alias/dhannow-$env-app" >/dev/null \
    || { echo "alias/dhannow-$env-app not found: run terraform apply first" >&2; exit 1; }
  put_secret navix/auth/secret "$(openssl rand -hex 32)"
  put_secret navix/mfa/encryption-key "$(openssl rand -base64 32)"
  if exists "${prefix}navix/pii/wrapped-data-key"; then
    echo "kept     ${prefix}navix/pii/wrapped-data-key (already set; never replace it)"
  else
    put_secret navix/pii/wrapped-data-key "$(aws kms generate-data-key --key-id "alias/dhannow-$env-pii" \
      --key-spec AES_256 --query CiphertextBlob --output text)"
  fi
  put_plain navix/bootstrap/admin-email "${BOOTSTRAP_ADMIN_EMAIL:-admin@dhannow.com}"
  put_secret navix/bootstrap/admin-password "$(admin_password)"
  cat <<EOF

Next:
  1. Copy ${prefix}navix/auth/secret into the staff console's AUTH_SECRET on Vercel (they must match).
  2. Read the first admin's password once (aws ssm get-parameter --with-decryption ...admin-password).
  3. Fill the provider and lender parameters, then: bash infra/scripts/ssm_check.sh $env
  4. After the admin has signed in and set up MFA, delete both navix/bootstrap/* parameters.
EOF
}

case "$cmd" in state|secrets) "$cmd" ;; *) echo "command must be state or secrets" >&2; exit 2 ;; esac
