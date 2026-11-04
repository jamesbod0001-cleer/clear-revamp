#!/usr/bin/env bash
# Deploys to testing. Sandbox is the default; CLEER_TESTING_PAYMENT_MODE=live opts into real money.
# It never touches the feature/ai-support-assistant stack or main.
#   ./scripts/deploy-testing.sh preflight   read-only checks
#   ./scripts/deploy-testing.sh backend     deploy the backend, pull outputs
#   ./scripts/deploy-testing.sh web         build and upload the web app
#   ./scripts/deploy-testing.sh hosting    apply security headers and the app-links rewrite
#   ./scripts/deploy-testing.sh domain      point testing.cleerpayments.com at this branch
set -euo pipefail
cd "$(dirname "$0")/.."

BRANCH=testing
REGION="${AWS_REGION:-eu-west-1}"
BACKEND_APP_ID="${CLEER_BACKEND_APP_ID:-d13yzvq5dhw2v2}"
HOSTING_APP_ID="${CLEER_HOSTING_APP_ID:-d29iuwfag2smf7}"
DOMAIN=cleerpayments.com
PREFIX=testing
AWS_ARGS=(--region "$REGION")
SECRETS=(BANK_CHECK_WEBHOOK_SECRET COURIER_MOCK_SECRET FLW_SANDBOX_CLIENT_ID FLW_SANDBOX_CLIENT_SECRET FLW_SECRET_HASH HANDOVER_CODE_KEY IDENTITY_API_KEY IDENTITY_APP_ID MESSAGING_API_KEY MESSAGING_INBOUND_SECRET NIN_PEPPER SHIPBUBBLE_API_KEY WHATSAPP_API_KEY )

export AWS_REGION="$REGION" CI=1 AWS_BRANCH="$BRANCH"
if [[ "${1:-}" == backend && -z "${CLEER_TESTING_PAYMENT_MODE:-}" ]]; then
  echo "Choose payment mode explicitly: CLEER_TESTING_PAYMENT_MODE=sandbox or live." >&2
  exit 1
fi
PAYMENT_MODE="${CLEER_TESTING_PAYMENT_MODE:-sandbox}"
case "$PAYMENT_MODE" in
  sandbox) export AMPLIFY_DATA_BUSINESS_ENV=sandbox ;;
  live) export AMPLIFY_DATA_BUSINESS_ENV=prod ;;
  *) echo "CLEER_TESTING_PAYMENT_MODE must be sandbox or live" >&2; exit 1 ;;
esac
export FLW_PAYMENTS_READY="${FLW_PAYMENTS_READY:-false}"
export FLW_HOSTED_CARDS_ENABLED="${FLW_HOSTED_CARDS_ENABLED:-false}"
export OTP_DELIVERY=aws # codes go through SNS and SES only
export PINPOINT_APP_ID=disabled # testing sends no push and shares no project
export CHECKOUT_REDIRECT_HOSTS="testing.cleerpayments.com"
export PUBLIC_WEB_BASE="https://testing.cleerpayments.com"
unset LOCK_CLIENT_ACCESS

ensure_branch() { # app-id
  aws amplify get-branch "${AWS_ARGS[@]}" --app-id "$1" --branch-name "$BRANCH" >/dev/null 2>&1 ||
    aws amplify create-branch "${AWS_ARGS[@]}" --app-id "$1" --branch-name "$BRANCH" --stage DEVELOPMENT --no-enable-auto-build >/dev/null
}

preflight() {
  aws sts get-caller-identity "${AWS_ARGS[@]}" --query Account --output text
  aws amplify get-app "${AWS_ARGS[@]}" --app-id "$BACKEND_APP_ID" --query 'app.name' --output text
  aws amplify get-app "${AWS_ARGS[@]}" --app-id "$HOSTING_APP_ID" --query 'app.name' --output text
  echo "Old branch auto-build (backend, hosting):"
  aws amplify get-branch "${AWS_ARGS[@]}" --app-id "$BACKEND_APP_ID" --branch-name feature/ai-support-assistant --query 'branch.enableAutoBuild' --output text || true
  aws amplify get-branch "${AWS_ARGS[@]}" --app-id "$HOSTING_APP_ID" --branch-name feature/ai-support-assistant --query 'branch.enableAutoBuild' --output text || true
  aws amplify list-jobs "${AWS_ARGS[@]}" --app-id "$BACKEND_APP_ID" --branch-name feature/ai-support-assistant --max-results 3 --query 'jobSummaries[].[jobId,status,commitId,startTime]' --output text || true
  echo "Current domain mapping:"
  aws amplify get-domain-association "${AWS_ARGS[@]}" --app-id "$HOSTING_APP_ID" --domain-name "$DOMAIN" --query 'domainAssociation.subDomains[].subDomainSetting' --output text || true
  local names missing=()
  names=$(aws ssm describe-parameters "${AWS_ARGS[@]}" --parameter-filters "Key=Name,Option=Contains,Values=/amplify/" --query 'Parameters[].Name' --output text | tr '\t' '\n' | grep -E "/amplify/(shared/$BACKEND_APP_ID|$BACKEND_APP_ID/$BRANCH)" || true)
  for s in "${SECRETS[@]}"; do grep -q "/$s\$" <<<"$names" || missing+=("$s"); done
  if ((${#missing[@]})); then echo "Secrets still to set: ${missing[*]}"; else echo "All secrets present."; fi
}

backend() {
  if [[ "$PAYMENT_MODE" == live ]]; then python3 scripts/check-testing-live-payments.py; fi
  ensure_branch "$BACKEND_APP_ID"
  # SES needs a verified sender: the testing domain once it is verified, otherwise the first verified identity.
  if [[ "$(aws sesv2 get-email-identity "${AWS_ARGS[@]}" --email-identity mail.testing.cleerpayments.com --query VerifiedForSendingStatus --output text 2>/dev/null)" == "True" ]]; then
    OTP_EMAIL_FROM="Cleer <no-reply@mail.testing.cleerpayments.com>"
  else
    OTP_EMAIL_FROM=$(aws sesv2 list-email-identities "${AWS_ARGS[@]}" --query 'EmailIdentities[?SendingEnabled]|[0].IdentityName' --output text)
  fi
  export OTP_EMAIL_FROM
  npm ci --ignore-scripts
  npx ampx pipeline-deploy --branch "$BRANCH" --app-id "$BACKEND_APP_ID"
  npx ampx generate outputs --app-id "$BACKEND_APP_ID" --branch "$BRANCH" --format dart --out-dir apps/cleer_user/lib
  npx ampx generate outputs --app-id "$BACKEND_APP_ID" --branch "$BRANCH" --out-dir apps/cleer_admin
}

web() {
  ensure_branch "$HOSTING_APP_ID"
  flutter pub get
  (cd apps/cleer_user && dart run build_runner build && flutter build web --release --dart-define=APP_ENV=testing --dart-define=SENTRY_DSN="${SENTRY_DSN:-}")
  # Amplify redirects files with no extension, and iOS refuses redirects, so a rewrite serves this copy.
  cp apps/cleer_user/build/web/.well-known/apple-app-site-association apps/cleer_user/build/web/.well-known/apple-app-site-association.json
  local zip; zip="$(mktemp -d)/web.zip"
  (cd apps/cleer_user/build/web && zip -qr "$zip" .)
  local out job url
  out=$(aws amplify create-deployment "${AWS_ARGS[@]}" --app-id "$HOSTING_APP_ID" --branch-name "$BRANCH" --output json)
  job=$(python3 -c 'import json,sys;print(json.load(sys.stdin)["jobId"])' <<<"$out")
  url=$(python3 -c 'import json,sys;print(json.load(sys.stdin)["zipUploadUrl"])' <<<"$out")
  curl -fsS -T "$zip" "$url"
  aws amplify start-deployment "${AWS_ARGS[@]}" --app-id "$HOSTING_APP_ID" --branch-name "$BRANCH" --job-id "$job" >/dev/null
  echo "Started job $job: https://$BRANCH.$HOSTING_APP_ID.amplifyapp.com"
}

hosting() {
  # Applies customHttp.yml and the app-links rewrite to the whole hosting app, including its other branches.
  local rules
  rules=$(aws amplify get-app "${AWS_ARGS[@]}" --app-id "$HOSTING_APP_ID" --query 'app.customRules' --output json | python3 -c '
import json,sys
source="/.well-known/apple-app-site-association"
rules=[r for r in json.load(sys.stdin) if r["source"]!=source]
print(json.dumps([{"source":source,"target":source+".json","status":"200"}]+rules))')
  aws amplify update-app "${AWS_ARGS[@]}" --app-id "$HOSTING_APP_ID" --custom-rules "$rules" --custom-headers "$(cat customHttp.yml)" >/dev/null
  echo "Hosting rules and headers applied."
}

domain() {
  # Keeps every other subdomain as it is and repoints only testing.
  local current updated
  current=$(aws amplify get-domain-association "${AWS_ARGS[@]}" --app-id "$HOSTING_APP_ID" --domain-name "$DOMAIN" --output json)
  updated=$(python3 -c '
import json,sys
subs=[s["subDomainSetting"] for s in json.load(sys.stdin)["domainAssociation"]["subDomains"]]
subs=[s for s in subs if s["prefix"]!="testing"]+[{"prefix":"testing","branchName":"testing"}]
print(json.dumps(subs))' <<<"$current")
  aws amplify update-domain-association "${AWS_ARGS[@]}" --app-id "$HOSTING_APP_ID" --domain-name "$DOMAIN" --sub-domain-settings "$updated" >/dev/null
  echo "Requested testing.$DOMAIN -> $BRANCH"
}

"${1:?preflight, backend, web, hosting or domain}"
