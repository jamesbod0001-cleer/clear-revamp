#!/usr/bin/env bash
# Checks a deployed testing environment from the outside. Sends no money and needs no login.
#   ./scripts/smoke-testing.sh https://testing.cleerpayments.com <graphql-url> <api-key> <webhook-url>
set -uo pipefail
SITE=$1 API=$2 KEY=$3 WEBHOOK=$4
fails=0
check() { if [[ "$2" == "$3" ]]; then echo "ok    $1"; else echo "FAIL  $1 (expected $3, got $2)"; fails=$((fails + 1)); fi; }
code() { curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$@"; }
gql() { curl -s --max-time 20 "$API" -H "x-api-key: $KEY" -H 'content-type: application/json' -d "$1"; }

check 'site loads' "$(code "$SITE")" 200
check 'iOS app links served without redirect' "$(code "$SITE/.well-known/apple-app-site-association")" 200
check 'iOS app links are JSON' "$(curl -s -o /dev/null -w '%{content_type}' --max-time 20 "$SITE/.well-known/apple-app-site-association" | cut -d';' -f1)" application/json
check 'Android app links' "$(code "$SITE/.well-known/assetlinks.json")" 200
check 'security header' "$(curl -sI --max-time 20 "$SITE" | grep -ci '^x-content-type-options: nosniff')" 1
check 'unsigned webhook refused' "$(code -X POST "$WEBHOOK" -d '{}')" 401
check 'forged signature refused' "$(code -X POST "$WEBHOOK" -H 'flutterwave-signature: forged' -d '{}')" 401
check 'forged v3 hash refused' "$(code -X POST "$WEBHOOK" -H 'verif-hash: forged' -d '{}')" 401
check 'public config readable' "$(gql '{"query":"query { publicLookup(kind: \"appConfig\") }"}' | grep -c minAppBuild)" 1
for m in 'flutterwaveProxy(method: \"POST\", endpoint: \"/direct-transfers\")' 'clientWrite(action: \"proofUrl\", input: \"{}\")' 'askSupportAgent(threadId: \"x\", message: \"hi\")'; do
  check "signed-out call refused: ${m%%(*}" "$(gql "{\"query\":\"mutation { $m }\"}" | grep -c Unauthorized)" 1
done
check 'signed-out agreements refused' "$(gql '{"query":"query { listAgreements { items { id } } }"}' | grep -c Unauthorized)" 1
echo; if ((fails)); then echo "$fails failed"; exit 1; fi; echo 'All passed.'
