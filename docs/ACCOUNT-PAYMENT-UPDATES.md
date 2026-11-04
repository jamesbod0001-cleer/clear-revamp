# Account, activity, chat and referral updates

## Account behavior

- Chat is enforced in the AppSync write pipeline. Buyer-created agreements require explicit seller acceptance; funding alone is not proof. On seller-created agreements, the buyer joining constitutes acceptance. Closed agreements cannot post new messages, and clients cannot forge system messages or substitute participants.
- PHONE accounts must stay strictly below **₦10,000 cumulative principal** across buying and selling. Reservations for both accounts commit atomically before contacting the processor. Concurrent agreements cannot spend the same headroom. Retries reuse a reservation; funding counts volume once. Unpaid cancellation releases its hold. Refunds retain successful lifetime volume.
- Domestic signup can defer identity verification while collecting display names. Phone confirmation remains required. Verified identity names stay locked. Real identity verification at or above the limit still requires a configured real identity provider.
- Home activity is independent of the new-account checklist. Rows open owner-scoped details, mark that item read, and link to an agreement only when the viewer participates. Scoped events and periodic reconciliation refresh activity.
- Agreements use participant-scoped names and scalar IDs without exposing another person's private User model. Titles, closed-state explanations, ratings and name searches use this projection. Missing nested profiles cannot change buyer/seller or initiator prompts.
- Referral onboarding is retryable with one deterministic row per referred account and stable codes. Reward credit, PAID status and the account's once-only marker commit together. A deal with the referrer does not qualify; a later genuine deal can. Rewards retry independently of completion counters. Cashback credit and its marker also commit together.
- Referral withdrawal debit and its pending record commit together. An uncertain response stays pending. A signed terminal failure restores the amount once without overwriting newer earnings; success settles it. Pending withdrawals without a terminal event require reconciliation. The displayed balance is available to withdraw, and no unimplemented fee discount is advertised.

## V4-only payments on testing

The user requested real payments on **testing.cleerpayments.com** and has only Flutterwave v4 credentials. The main app's production OAuth pair passed authentication and a production read-only bank lookup. Testing's different override was replaced securely with that validated pair. Main configuration was not modified, no secrets were put in source or chat, and no money moved.

V4 bank transfer and USSD do not require v3 credentials. Hosted cards are optional legacy compatibility, explicitly enabled only with `FLW_HOSTED_CARDS_ENABLED=true`. The default v4-only deployment does not bind or request v3 secrets and does not advertise unconfigured card checkout. Flutterwave's documented v4 direct-card flow requires separate card encryption setup; it has not been enabled here.

`bash scripts/set-testing-flutterwave.sh live` now prompts only for v4 client ID, client secret and webhook hash. The existing validated values are already stored. `python3 scripts/check-testing-live-payments.py` uses read-only authentication and bank requests; optional v3 validation runs only when legacy hosted cards are explicitly enabled. It never prints credentials or balances.

Backend deployment requires an explicit `CLEER_TESTING_PAYMENT_MODE=sandbox|live` so a future deployment cannot silently change payment rails. Live deployments set `AMPLIFY_DATA_BUSINESS_ENV=prod`. Customer IDs are isolated by payment environment; old unscoped IDs are not reused. Existing testing financial rows must be reviewed before switching rails.

## One merchant webhook URL

The merchant dashboard accepts a single URL. A testing-owned payment webhook gateway validates the v4 HMAC signature and forwards the original raw body and signature to both existing main and testing webhook functions. Each backend resolves only its own records. The main backend and its direct webhook URL remain intact. A failed delivery returns 503 so the provider retries rather than dropping either environment's update. Requests cannot choose destinations or redirect delivery to another host.

The main destination is `MAIN_FLUTTERWAVE_WEBHOOK_URL`, and the testing destination is linked to the deployed testing webhook. Live testing synthesis requires the main destination to be supplied. The deployed main signature-secret SSM reference was resolved and verified to match testing's copied live hash.

Real payment initiation is held with `FLW_PAYMENTS_READY=false` until the merchant URL is changed to the tested shared gateway. The hold is enforced for collections and referral withdrawals and reflected in checkout. After merchant cutover is confirmed, set `FLW_PAYMENTS_READY=true` on client-write, flutterwave-proxy, growth-action and public-lookup and persist that setting for subsequent deployments. The full real-payment, settlement, release and refund cycle remains a customer-authorized live acceptance check; mocked tests and synthetic webhook delivery do not prove bank settlement.

## Verification

Earlier deployed checks used suppressed-message temporary identities with external notifications disabled and verified participant names, chat acceptance, ownership of activity details and concurrent real DynamoDB reservations. Temporary identities and records were removed, with no processor requests or financial movement. Local tests cover these policies and referral retries, payout timeouts and failed-withdrawal compensation. Follow-up gateway tests cover HMAC rejection, exact body/signature forwarding to both destinations, transport encoding, target restrictions and retry behavior.

Official references: [v4 card flow](https://developer.flutterwave.com/v4.0/docs/charging-a-card), [v4 environments](https://developer.flutterwave.com/v4.0/docs/environments), and [webhooks](https://developer.flutterwave.com/v4.0/docs/webhooks).

## Deployed v4 gateway verification

The shared URL is `https://t4cr7wuqex4louaxijrura4eda0eccam.lambda-url.eu-west-1.on.aws/`. A signed synthetic event with an unknown payment reference received HTTP 200 only after both existing backend handlers acknowledged it. Invalid signatures returned 401. The deployed public configuration reports live v4, bank transfer and USSD, hosted cards disabled, and payment initiation held until merchant cutover. No charge or transfer was initiated. Testing's payment webhook timeout was increased from three to fifteen seconds to allow its provider-verification and database requests to complete within the gateway's twenty-second delivery deadline.
