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
export FLW_INTERNATIONAL_CARDS_ENABLED="${FLW_INTERNATIONAL_CARDS_ENABLED:-false}"
# Testing deployments never forward payment events to main. Copying credentials
# does not require replacing the merchant's existing webhook configuration.
export FLW_SHARED_WEBHOOK_ENABLED=false
unset MAIN_FLUTTERWAVE_WEBHOOK_URL
export OTP_DELIVERY=aws # codes go through SNS and SES only
export PINPOINT_APP_ID=disabled # testing sends no push and shares no project
export CHECKOUT_REDIRECT_HOSTS="testing.cleerpayments.com"
export PUBLIC_WEB_BASE="https://testing.cleerpayments.com"
# The Cleer pictures at the top of WhatsApp messages are served by the testing site itself (web/wa).
export WHATSAPP_MEDIA_BASE="$PUBLIC_WEB_BASE/wa"
unset LOCK_CLIENT_ACCESS
# Testing has only the web app, which already opens proof files through server links, so other customers' files stay closed.
export LOCK_PROOF_FILES=true

check_provider_config() {
  local failed=0 secret_name
  if [[ -n "${GOOGLE_PLACES_SECRET_ID:-}" ]]; then
    if ! aws secretsmanager describe-secret "${AWS_ARGS[@]}" --secret-id "$GOOGLE_PLACES_SECRET_ID" >/dev/null; then
      echo "Google Places needs an accessible testing secret in Secrets Manager." >&2
      failed=1
    fi
  fi
  if [[ "$PAYMENT_MODE" == sandbox && "${IDENTITY_PROVIDER:-}" == dojah && "${IDENTITY_LIVE_ON_TESTING:-}" == true ]]; then
    # Real ID checks on testing while payments stay in the sandbox (IDENTITY_LIVE_ON_TESTING=true). Dojah bills each check.
    # It needs Dojah's live key in its own secret, never the sandbox one.
    export DOJAH_BASE_URL="${DOJAH_BASE_URL:-https://api.dojah.io}"
    if [[ "${DOJAH_BASE_URL%/}" != https://api.dojah.io ]]; then
      echo "Live ID checks on testing need DOJAH_BASE_URL=https://api.dojah.io." >&2
      failed=1
    fi
    if [[ -z "${DOJAH_APP_ID:-}" || -z "${DOJAH_SECRET_ID:-}" || "${DOJAH_SECRET_ID:-}" == cleer/testing/dojah ]] ||
      ! aws secretsmanager describe-secret "${AWS_ARGS[@]}" --secret-id "$DOJAH_SECRET_ID" >/dev/null 2>&1; then
      echo "Live ID checks on testing need DOJAH_APP_ID and a DOJAH_SECRET_ID holding Dojah's live key (e.g. cleer/testing/dojah-live), not the sandbox secret." >&2
      failed=1
    fi
  elif [[ "$PAYMENT_MODE" == sandbox && "${IDENTITY_PROVIDER:-}" == dojah ]]; then
    export DOJAH_BASE_URL="${DOJAH_BASE_URL:-https://sandbox.dojah.io}"
    export IDENTITY_LIVENESS_PATH="${IDENTITY_LIVENESS_PATH:-/api/v1/ml/liveness}"
    if [[ "${DOJAH_BASE_URL%/}" != https://sandbox.dojah.io ]]; then
      echo "Use the Dojah sandbox URL for a testing sandbox deployment." >&2
      failed=1
    fi
  fi
  # verify-identity refuses the Dojah sandbox without the Secrets Manager key, so a deploy without these turns
  # identity checks off on testing with only a 401 in the logs (happened on 2026-11-28).
  if [[ "${IDENTITY_PROVIDER:-}" == dojah && "${DOJAH_BASE_URL%/}" == https://sandbox.dojah.io ]]; then
    if [[ -z "${DOJAH_APP_ID:-}" || -z "${DOJAH_SECRET_ID:-}" ]] ||
      ! aws secretsmanager describe-secret "${AWS_ARGS[@]}" --secret-id "$DOJAH_SECRET_ID" >/dev/null 2>&1; then
      echo "Dojah sandbox needs DOJAH_APP_ID and an accessible DOJAH_SECRET_ID (e.g. cleer/testing/dojah)." >&2
      failed=1
    fi
  fi
  if [[ ",${COURIER_PROVIDERS:-mock}," =~ ,[[:space:]]*fez[[:space:]]*, ]]; then
    export FEZ_BASE_URL="${FEZ_BASE_URL:-https://apisandbox.fezdelivery.co/v1}"
    if [[ "$PAYMENT_MODE" == sandbox && "${FEZ_BASE_URL%/}" != https://apisandbox.fezdelivery.co/v1 ]]; then
      echo "Use the Fez sandbox URL for a testing sandbox deployment." >&2
      failed=1
    fi
    for secret_name in FEZ_USER_ID FEZ_PASSWORD FEZ_SECRET_KEY; do
      # Branch secrets live under /amplify/<app>/<branch>-branch-<hash>/NAME (where set-testing-secrets.sh writes them).
      if ! aws ssm describe-parameters "${AWS_ARGS[@]}" \
        --parameter-filters "Key=Name,Option=Contains,Values=/$secret_name" \
        --query 'Parameters[?Type==`SecureString`].Name' --output text | tr '\t' '\n' | grep -q "^/amplify/$BACKEND_APP_ID/$BRANCH-branch-[^/]*/$secret_name\$"; then
        echo "Missing testing Amplify secret: $secret_name" >&2
        failed=1
      fi
    done
  fi
  if [[ ",${COURIER_PROVIDERS:-mock}," =~ ,[[:space:]]*dellyman[[:space:]]*, ]]; then
    # Testing never holds Dellyman's live key, whatever the payment mode: only the test address, and a secret that says "test".
    export DELLYMAN_BASE_URL="${DELLYMAN_BASE_URL:-https://dev.dellyman.com/api/v3.0}"
    if [[ "${DELLYMAN_BASE_URL%/}" != https://dev.dellyman.com/api/v3.0 ]]; then
      echo "Testing uses Dellyman's test address only (https://dev.dellyman.com/api/v3.0)." >&2
      failed=1
    fi
    if [[ -z "${DELLYMAN_SECRET_ID:-}" ]] ||
      [[ "$(aws secretsmanager get-secret-value "${AWS_ARGS[@]}" --secret-id "$DELLYMAN_SECRET_ID" --query SecretString --output text 2>/dev/null |
        node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{const j=JSON.parse(s);console.log(j.apiKey&&j.environment==="test"?"ok":"bad")}catch{console.log("bad")}})')" != ok ]]; then
      echo "Dellyman needs DELLYMAN_SECRET_ID (e.g. cleer/testing/dellyman): a readable secret with apiKey and environment \"test\"." >&2
      failed=1
    fi
  fi
  return "$failed"
}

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
  for s in "${SECRETS[@]}"; do
    if [[ "${IDENTITY_PROVIDER:-}" == dojah && "$PAYMENT_MODE" == sandbox ]]; then
      case "$s" in IDENTITY_API_KEY|IDENTITY_APP_ID) continue ;; esac
    fi
    grep -q "/$s\$" <<<"$names" || missing+=("$s")
  done
  if [[ "${IDENTITY_PROVIDER:-}" == dojah && "$PAYMENT_MODE" == sandbox ]]; then
    [[ -n "${DOJAH_APP_ID:-}" ]] || missing+=(DOJAH_APP_ID)
    if [[ -z "${DOJAH_SECRET_ID:-}" ]] || ! aws secretsmanager describe-secret "${AWS_ARGS[@]}" --secret-id "$DOJAH_SECRET_ID" >/dev/null 2>&1; then
      missing+=("accessible Dojah sandbox secret (DOJAH_SECRET_ID)")
    fi
  fi
  if ((${#missing[@]})); then echo "Secrets still to set: ${missing[*]}"; else echo "All secrets present."; fi
  check_provider_config
}

backend() {
  check_provider_config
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
  node scripts/web-csp.mjs # the page's Content-Security-Policy tag must match the header (scripts/web-csp.mjs)
  ensure_branch "$HOSTING_APP_ID"
  flutter pub get
  # Flutter can reuse a stale web plugin registrant from this cache, which silently ships web plugins
  # (mic recording, for one) with nothing behind them. Always regenerate it.
  rm -rf apps/cleer_user/.dart_tool/flutter_build
  # Stadia Maps tiles. No key: Stadia allows the site by its domain (testing.cleerpayments.com is on the allowed list),
  # and anything in a web build is public. The Stadia key is for mobile and server use only; never pass it here.
  local stadia_tiles='https://tiles.stadiamaps.com/tiles/alidade_smooth/{z}/{x}/{y}{r}.png'
  local MAP_TILE_URL="${MAP_TILE_URL:-$stadia_tiles}"
  local MAP_ATTRIBUTION="${MAP_ATTRIBUTION:-© Stadia Maps © OpenMapTiles © OpenStreetMap}"
  # CanvasKit stays on www.gstatic.com (no --no-web-resources-cdn): Google serves its .wasm at 1.63 MB, this host's
  # on-the-fly compression at 2.13 MB, half a megabyte more on every first visit (measured 31 Dec 2026).
  (cd apps/cleer_user && dart run build_runner build && flutter build web --release --dart-define=APP_ENV=testing --dart-define=SENTRY_DSN="${SENTRY_DSN:-}" \
    --dart-define=MAP_TILE_URL="$MAP_TILE_URL" --dart-define=MAP_ATTRIBUTION="$MAP_ATTRIBUTION" \
    --dart-define=CLEER_VENDOR_AI="${CLEER_VENDOR_AI:-false}") # the seller's WhatsApp business assistant screen; only with VENDOR_AI_ENABLED=true on the backend
  # Flutter keeps ~90% of the ligature-carrying icon fonts; trim them to the icons the code uses (~1 MB less per first load).
  local ft="${TMPDIR:-/tmp}/cleer-fonttools"
  [[ -x "$ft/bin/python" ]] || { python3 -m venv "$ft" && "$ft/bin/pip" install -q fonttools==4.60.1; }
  "$ft/bin/python" scripts/trim-icon-fonts.py apps/cleer_user/build/web apps/cleer_user/lib packages/cleer_ui/lib
  # Start the fonts and the backend settings downloading with the page, not after main.dart.js has run.
  node scripts/web-preload.mjs apps/cleer_user/build/web
  # The host compresses files only up to 10 MB. Above that the app script goes out at full size (5 times the download).
  local main_bytes; main_bytes=$(wc -c < apps/cleer_user/build/web/main.dart.js)
  # The margin can be narrowed for one deploy with CLEER_MAIN_JS_MAX (never to 10 MB or more).
  local main_max="${CLEER_MAIN_JS_MAX:-9800000}"
  if (( main_max >= 10000000 )); then echo "CLEER_MAIN_JS_MAX must stay under 10 MB" >&2; exit 1; fi
  if (( main_bytes >= main_max )); then
    echo "main.dart.js is $main_bytes bytes: too close to the 10 MB compression limit. Move more code into deferred imports." >&2
    exit 1
  fi
  # Amplify redirects files with no extension, and iOS refuses redirects, so a rewrite serves this copy.
  cp apps/cleer_user/build/web/.well-known/apple-app-site-association apps/cleer_user/build/web/.well-known/apple-app-site-association.json
  # Manual hosting consumes branch headers from the uploaded artifacts.
  cp customHttp.yml apps/cleer_user/build/web/customHttp.yml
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
  # Applies customHttp.yml and the rewrites to the whole hosting app (testing, testing-admin, old feature branch).
  # Its Content-Security-Policy covers both sites and must keep its limits (scripts/web-csp.mjs).
  node scripts/web-csp.mjs
  # App paths (no file extension) are served index.html directly with 200. The old 404-200 fallback made every
  # deep link (/a/CODE, /home) take a 301 to a trailing slash and then a 404 before the app loaded.
  # WA-Share: shared deal links (/a/<code>) go through the link-preview function, which serves the same app page with a
  # preview naming the deal's creator by first name. Without the backend's output, they stay on the plain page.
  # The same rule sends the preview's picture, /a/<code>.png (one path segment too), to that function: it draws the
  # deal's card on the blank cards the web build ships under /link-card/, so deploy web before or with the backend.
  # WhatsApp deal cards (/wa/card/<name>.png) go through the wa-card function, which draws the deal's amount on its card.
  local preview cards
  preview=$(python3 -c 'import json,sys
try: print(json.load(open(sys.argv[1]))["custom"]["linkPreviewUrl"].rstrip("/"))
except Exception: print("")' apps/cleer_admin/amplify_outputs.json)
  [[ -n "$preview" ]] || echo "No linkPreviewUrl in apps/cleer_admin/amplify_outputs.json: run backend first. Deal links keep the plain preview." >&2
  cards=$(python3 -c 'import json,sys
try: print(json.load(open(sys.argv[1]))["custom"]["waCardUrl"].rstrip("/"))
except Exception: print("")' apps/cleer_admin/amplify_outputs.json)
  [[ -n "$cards" ]] || echo "No waCardUrl in apps/cleer_admin/amplify_outputs.json: run backend first. WhatsApp deal cards go without the amount." >&2
  local rules
  rules=$(PREVIEW="$preview" CARDS="$cards" python3 -c '
import json, os
aasa="/.well-known/apple-app-site-association"
spa="</^[^.]+$|\\.(?!(css|gif|ico|jpg|jpeg|js|mjs|png|txt|svg|woff|woff2|ttf|otf|map|json|webp|wasm|bin|frag|xml|html|yml|pdf)$)([^.]+$)/>"
preview=[{"source":"/a/<code>","target":os.environ["PREVIEW"]+"/a/<code>","status":"200"}] if os.environ.get("PREVIEW","").startswith("https://") else []
cards=[{"source":"/wa/card/<*>","target":os.environ["CARDS"]+"/wa/card/<*>","status":"200"}] if os.environ.get("CARDS","").startswith("https://") else []
print(json.dumps(preview+cards+[
  {"source":aasa,"target":aasa+".json","status":"200"},
  {"source":"/assets/NOTICES","target":"/assets/NOTICES.txt","status":"200"},
  {"source":spa,"target":"/index.html","status":"200"},
  {"source":"/<*>","target":"/index.html","status":"404-200"}]))')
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
