#!/usr/bin/env bash
# Confirms a sign-up on the TESTING user pool whose code never arrived, and sets a permanent password,
# so the account can log in with email + password. Testing only; never run against another pool.
#   ./scripts/confirm-testing-user.sh you@example.com 'Your-Password-123'
set -euo pipefail
REGION="${AWS_REGION:-eu-west-1}"
POOL="eu-west-1_nxYdSXpxO"   # testing branch of app d13yzvq5dhw2v2
EMAIL="${1:?email}"; PASSWORD="${2:?password (8+ chars, upper, lower, number)}"

ACCOUNT=$(aws sts get-caller-identity --query Account --output text) || { echo "AWS credentials are missing or expired." >&2; exit 1; }
echo "Account: $ACCOUNT · pool: $POOL"

# Newest user with that email (sign-ups retried several times leave older copies behind).
USERNAME=$(aws cognito-idp list-users --region "$REGION" --user-pool-id "$POOL" --filter "email = \"$EMAIL\"" \
  --query 'sort_by(Users,&UserCreateDate)[-1].Username' --output text)
[[ -n "$USERNAME" && "$USERNAME" != "None" ]] || { echo "No user with email $EMAIL in the testing pool." >&2; exit 1; }
STATUS=$(aws cognito-idp admin-get-user --region "$REGION" --user-pool-id "$POOL" --username "$USERNAME" --query UserStatus --output text)
echo "Found user (status $STATUS)"

if [[ "$STATUS" == "UNCONFIRMED" ]]; then
  aws cognito-idp admin-confirm-sign-up --region "$REGION" --user-pool-id "$POOL" --username "$USERNAME"
fi
aws cognito-idp admin-update-user-attributes --region "$REGION" --user-pool-id "$POOL" --username "$USERNAME" \
  --user-attributes Name=email_verified,Value=true Name=phone_number_verified,Value=true
aws cognito-idp admin-set-user-password --region "$REGION" --user-pool-id "$POOL" --username "$USERNAME" --password "$PASSWORD" --permanent
echo "Done. Log in at https://testing.cleerpayments.com with $EMAIL and the password you chose."
