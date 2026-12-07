#!/usr/bin/env bash
# Creates the secrets for the testing branch only. Other branches, including main, are untouched.
# Random values are generated here and never shown. Run with AWS credentials in your terminal.
# Existing values are kept, so re-running won't invalidate handover codes.
set -euo pipefail
cd "$(dirname "$0")/.."
REGION="${AWS_REGION:-eu-west-1}"
APP_ID="${CLEER_BACKEND_APP_ID:-d13yzvq5dhw2v2}"

STACK=$(node --input-type=module -e "
import { BackendIdentifierConversions as B } from '@aws-amplify/platform-core';
console.log(B.toStackName({ namespace: '$APP_ID', name: 'testing', type: 'branch' }));")
HASH="${STACK##*-branch-}"
[[ -n "$HASH" && "$STACK" == *testing-branch-* ]] || { echo "Could not work out the branch path: $STACK" >&2; exit 1; }
PREFIX="/amplify/$APP_ID/testing-branch-$HASH"
echo "Account: $(aws sts get-caller-identity --query Account --output text)"
echo "Writing under: $PREFIX"

put() {
  local file; file=$(mktemp); chmod 600 "$file"
  printf '%s' "$2" > "$file"
  if aws ssm put-parameter --region "$REGION" --name "$PREFIX/$1" --type SecureString --value "file://$file" --no-overwrite >/dev/null 2>&1; then
    echo "set   $1"
  else
    echo "kept  $1"
  fi
  rm -f "$file"
}

# Replace mode, for courier credentials only: ./scripts/set-testing-secrets.sh replace NAME [NAME...]
# Each value is read from the environment variable of the same name and is never printed.
if [[ "${1:-}" == replace ]]; then
  shift
  for name in "$@"; do
    case "$name" in SHIPBUBBLE_API_KEY|FEZ_USER_ID|FEZ_PASSWORD|FEZ_SECRET_KEY) ;; *) echo "Only courier secrets can be replaced: $name" >&2; exit 1 ;; esac
    value="${!name:-}"
    [[ -n "$value" ]] || { echo "Set $name in the environment first." >&2; exit 1; }
    file=$(mktemp); chmod 600 "$file"; printf '%s' "$value" > "$file"
    aws ssm put-parameter --region "$REGION" --name "$PREFIX/$name" --type SecureString --value "file://$file" --overwrite >/dev/null
    rm -f "$file"; echo "replaced $name"
  done
  exit 0
fi

for name in HANDOVER_CODE_KEY NIN_PEPPER BANK_CHECK_WEBHOOK_SECRET MESSAGING_INBOUND_SECRET COURIER_MOCK_SECRET; do
  put "$name" "$(openssl rand -hex 32)"
done

# Placeholders. FLW_PROD_* here stop live keys reaching testing functions from the shared secrets.
for name in FLW_PROD_CLIENT_ID FLW_PROD_CLIENT_SECRET FLW_V3_SECRET_KEY FLW_V3_WEBHOOK_HASH IDENTITY_API_KEY IDENTITY_APP_ID MESSAGING_API_KEY WHATSAPP_API_KEY SHIPBUBBLE_API_KEY; do
  put "$name" 'not-used-in-testing'
done

echo "Done: $(aws ssm describe-parameters --region "$REGION" --parameter-filters "Key=Name,Option=BeginsWith,Values=$PREFIX" --query 'length(Parameters)' --output text) secrets on the testing branch."
