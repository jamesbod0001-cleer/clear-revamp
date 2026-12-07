#!/usr/bin/env bash
# Sets up mail.testing.cleerpayments.com as the SES sender for testing, then redeploys the testing backend.
# Only ever CREATES new records under that subdomain: if one already exists, Route 53 rejects the whole
# batch and nothing changes. Existing cleerpayments.com records are never edited.
set -euo pipefail
REGION="${AWS_REGION:-eu-west-1}"
DOMAIN=mail.testing.cleerpayments.com
MAIL_FROM="bounce.$DOMAIN"
ZONE=Z0093342E955THFZBKWE

aws sts get-caller-identity --query Account --output text >/dev/null || { echo "AWS credentials are missing or expired." >&2; exit 1; }

if ! aws sesv2 get-email-identity --region "$REGION" --email-identity "$DOMAIN" >/dev/null 2>&1; then
  aws sesv2 create-email-identity --region "$REGION" --email-identity "$DOMAIN" >/dev/null
fi
aws sesv2 put-email-identity-mail-from-attributes --region "$REGION" --email-identity "$DOMAIN" \
  --mail-from-domain "$MAIL_FROM" --behavior-on-mx-failure USE_DEFAULT_VALUE

TOKENS=$(aws sesv2 get-email-identity --region "$REGION" --email-identity "$DOMAIN" --query 'DkimAttributes.Tokens' --output text)
BATCH=$(mktemp)
python3 - "$DOMAIN" "$MAIL_FROM" "$REGION" $TOKENS > "$BATCH" <<'EOF'
import json, sys
domain, mail_from, region, *tokens = sys.argv[1:]
def record(name, kind, value):
    return {"Action": "CREATE", "ResourceRecordSet": {"Name": name, "Type": kind, "TTL": 300, "ResourceRecords": [{"Value": value}]}}
changes = [record(f"{t}._domainkey.{domain}", "CNAME", f"{t}.dkim.amazonses.com") for t in tokens]
changes += [
    record(mail_from, "MX", f"10 feedback-smtp.{region}.amazonses.com"),
    record(mail_from, "TXT", '"v=spf1 include:amazonses.com ~all"'),
    record(f"_dmarc.{domain}", "TXT", '"v=DMARC1; p=none"'),
]
print(json.dumps({"Comment": "SES sending for testing only", "Changes": changes}))
EOF
echo "Adding these new records:"
python3 -c "import json,sys;[print(' ',c['ResourceRecordSet']['Type'],c['ResourceRecordSet']['Name']) for c in json.load(open(sys.argv[1]))['Changes']]" "$BATCH"
aws route53 change-resource-record-sets --hosted-zone-id "$ZONE" --change-batch "file://$BATCH" --query 'ChangeInfo.Status' --output text
rm -f "$BATCH"

echo "Waiting for SES to verify the domain (up to 15 minutes)..."
for _ in $(seq 1 36); do
  STATUS=$(aws sesv2 get-email-identity --region "$REGION" --email-identity "$DOMAIN" --query 'VerifiedForSendingStatus' --output text)
  [[ "$STATUS" == "True" ]] && break
  sleep 25
done
[[ "$STATUS" == "True" ]] || { echo "Not verified yet. Re-check later, then run: ./scripts/deploy-testing.sh backend" >&2; exit 1; }

echo "Verified. Redeploying the testing backend..."
"$(dirname "$0")/deploy-testing.sh" backend
echo "Done. Codes now come from no-reply@$DOMAIN."
