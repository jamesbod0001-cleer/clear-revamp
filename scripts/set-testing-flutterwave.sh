#!/usr/bin/env bash
# Sets Flutterwave secrets for the testing branch only. Typed values are hidden.
# Usage: bash scripts/set-testing-flutterwave.sh sandbox|live|live-card
# Press Enter at a prompt to leave that secret as it is. Other branches are untouched.
set -euo pipefail
MODE="${1:-sandbox}"
CARD_ONLY=false
case "$MODE" in
  sandbox|live) ;;
  live-card) MODE=live; CARD_ONLY=true ;;
  *) echo "Usage: $0 sandbox|live|live-card" >&2; exit 1 ;;
esac
REGION="${AWS_REGION:-eu-west-1}"
PREFIX="/amplify/d13yzvq5dhw2v2/testing-branch-8a7e7bcb99"

AWS_ARGS=()
if [[ -n "${AWS_PROFILE:-}" ]]; then AWS_ARGS+=(--profile "$AWS_PROFILE"); fi

ACCOUNT=$(aws "${AWS_ARGS[@]}" sts get-caller-identity --query Account --output text) || { echo "AWS credentials are missing or expired. Refresh them and run this again." >&2; exit 1; }
[[ "$ACCOUNT" == "682718097244" ]] || { echo "Unexpected AWS account; stopping." >&2; exit 1; }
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
  if [[ "$MODE" == live && "$1" == FLW_V3_LIVE_SECRET_KEY && "$value" == *TEST* ]]; then
    echo "A sandbox hosted-card key cannot be used for live payments." >&2; exit 1
  fi
  file=$(mktemp)
  chmod 600 "$file"
  printf '%s' "$value" > "$file"
  if ! aws "${AWS_ARGS[@]}" ssm put-parameter --region "$REGION" --name "$PREFIX/$1" --type SecureString --value "file://$file" --overwrite >/dev/null; then
    rm -f "$file"
    echo "Could not save $1. Check AWS access and retry." >&2
    exit 1
  fi
  rm -f "$file"
  echo "set   $1"
}

if [[ "$CARD_ONLY" == true ]]; then
  put FLW_V3_LIVE_SECRET_KEY
  echo "Live hosted-card key saved for testing only. Existing OAuth credentials and webhook hashes were preserved."
  exit 0
fi

if [[ "$MODE" == live ]]; then
  put FLW_PROD_CLIENT_ID
  put FLW_PROD_CLIENT_SECRET
else
  put FLW_SANDBOX_CLIENT_ID
  put FLW_SANDBOX_CLIENT_SECRET
fi
if [[ "$MODE" == live ]]; then
  put FLW_LIVE_SECRET_HASH
  put FLW_V3_LIVE_SECRET_KEY
  put FLW_V3_LIVE_WEBHOOK_HASH
else
  put FLW_SECRET_HASH
  put FLW_V3_SECRET_KEY
  put FLW_V3_WEBHOOK_HASH
fi
echo "Secrets saved for testing only. This does not activate live payments or move money."
