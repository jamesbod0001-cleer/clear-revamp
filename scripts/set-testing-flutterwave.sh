#!/usr/bin/env bash
# Sets Flutterwave sandbox secrets for the testing branch only. Typed values are hidden.
# Press Enter at a prompt to leave that secret as it is. Other branches are untouched.
set -euo pipefail
REGION="${AWS_REGION:-eu-west-1}"
PREFIX="/amplify/d13yzvq5dhw2v2/testing-branch-8a7e7bcb99"

ACCOUNT=$(aws sts get-caller-identity --query Account --output text) || { echo "AWS credentials are missing or expired. Refresh them and run this again." >&2; exit 1; }
echo "Account: $ACCOUNT"
echo "Writing under: $PREFIX"

put() {
  local value file
  read -r -s -p "$1: " value
  echo
  if [[ -z "$value" ]]; then
    echo "skip  $1"
    return
  fi
  file=$(mktemp)
  chmod 600 "$file"
  printf '%s' "$value" > "$file"
  aws ssm put-parameter --region "$REGION" --name "$PREFIX/$1" --type SecureString --value "file://$file" --overwrite >/dev/null
  rm -f "$file"
  echo "set   $1"
}

put FLW_SANDBOX_CLIENT_ID
put FLW_SANDBOX_CLIENT_SECRET
put FLW_SECRET_HASH
put FLW_V3_SECRET_KEY
put FLW_V3_WEBHOOK_HASH
echo "Done."
