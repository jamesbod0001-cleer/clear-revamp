# Account, activity, chat and referral updates

## Behavior

- Chat posting is checked against the authoritative agreement in the AppSync write pipeline. Both participants must have accepted; sender-created agreements require seller acceptance, and recipient-created agreements require the buyer to join. Clients cannot submit system messages or substitute the message participants. Closed agreements cannot send new messages.
- Unverified PHONE accounts must stay **strictly below ₦10,000 cumulative agreement principal**, counting both buying and selling. Reservations for both accounts commit in one DynamoDB transaction before creating a processor payment. Concurrent payments cannot independently spend the same headroom. Repeated payment attempts reuse their agreement reservation. Funding moves reserved volume into permanent lifetime volume once; cancelling an unpaid agreement frees its reservation. Refunds do not reset lifetime volume.
- Identity verification can be deferred during domestic signup; display names are collected before password setup. Phone confirmation remains required. Verified identity names remain locked. An undecided identity provider does not become a real verification provider by switching payment modes.
- Activity appears independently of the new-account checklist. Home and timeline rows open an owner-scoped details page, mark that item read, and link to its agreement only when the reader participates. Subscription changes and periodic reconciliation refresh activity.
- Agreement readers receive a participant-scoped projection of names and IDs without opening another person's private User model. Names and descriptions replace indefinite loading titles. Buyer/seller UI actions use the agreement's scalar IDs when nested private User models are absent.
- Referral onboarding uses a deterministic row per referred account and stable share codes. Reward balance credit, referral PAID status, and the referee's once-only marker commit atomically. A deal with the referrer does not qualify; a later genuine deal still can. Reward processing retries independently of completion counters. Cashback markers and credits also commit together.
- Withdrawal debit and its durable pending record commit together. An uncertain processor response stays pending instead of restoring a spendable balance and risking a second payout. Signed terminal transfer webhooks settle success or atomically restore a failed withdrawal exactly once, preserving newer earnings. Pending withdrawals with no terminal webhook require reconciliation. The UI labels the balance as available to withdraw and no longer advertises an unimplemented ₦500 fee discount.

## Testing live payments

The requested live-money host is **testing.cleerpayments.com**. Production and other hosting branches are not the target.

`bash scripts/set-testing-flutterwave.sh live` accepts credentials through hidden terminal prompts and stores them as testing-branch SecureStrings. Production OAuth credentials, live v3 keys and live webhook hashes are separate from sandbox keys. Replacing these values does not switch the deployed application.

`python3 scripts/check-testing-live-payments.py` validates account identity and makes read-only v4 authentication/bank and v3 balance requests. It prints no keys, tokens, account balances or personal data. `CLEER_TESTING_PAYMENT_MODE=live bash scripts/deploy-testing.sh backend` requires those checks to pass before deploying with `AMPLIFY_DATA_BUSINESS_ENV=prod`. The default remains sandbox. Payment customer IDs are stored separately for sandbox and live; old unscoped IDs are not reused. Checkout displays the backend's actual payment mode.

Before first activation, inventory sandbox financial records and reconcile or isolate any pending charges, payouts, refunds or withdrawals; changing credentials cannot convert those records into real payments. Verify both live merchant webhook configurations against the deployed function URL and matching secret hashes. A real customer-authorized payment, settlement, release and refund remain live acceptance checks; local mocked tests are not proof that the merchant account can settle money.

The initial read-only inspection found four legacy agreements (three CANCELLED and one AWAITING_RECIPIENT), no Transaction, Payout, Refund or ReferralWithdrawal rows, and rejected configured credentials (HTTP 401). Live activation is pending valid live credentials and webhook setup.

Official Flutterwave references: [v4 environments](https://developer.flutterwave.com/v4.0/docs/environments), [authentication](https://developer.flutterwave.com/v4.0/docs/authentication), and [webhooks](https://developer.flutterwave.com/v4.0/docs/webhooks).

## Validation

Backend type checks and synthesis passed. Local suites passed: 127 backend tests, 58 customer tests and 16 admin tests; both web release builds succeeded. The apps have existing analyzer warnings/informational findings, with zero analyzer errors.

The deployed testing integration check passed using temporary suppressed-message identities with external notification channels disabled: participant-only names, chat rejection before acceptance and acceptance afterward, duplicate-participant rejection, concurrent real DynamoDB reservations, cancellation release, and owner-only activity details/read status. All synthetic identities and records were removed. Funding deliberately stopped at redirect validation, before transaction creation or any processor request.

## 4 November follow-up

Chat no longer treats a funded buyer-created agreement as evidence that the seller accepted: the explicit acceptance record is required. Seller-created agreements continue to use the buyer joining as acceptance. Closed-agreement explanations use the named actor when known; system changes are not attributed to the counterparty. Agreement action prompts, ratings and name searches use the scoped name/ID projection when private nested User models are unavailable. Joined accounts with an unavailable name are not incorrectly labelled as having never joined.

Backend regression tests (128 cases), the existing customer suite and new name/initiator tests passed. The customer release web build succeeded. Deployment of this follow-up requires renewing the expired AWS testing session; the original release remains deployed until then.

## Existing main-app live credentials

On 4 November, the public Framer site and the Flutter app bundle were inspected without finding readable Flutterwave secret keys. The app's public AppSync endpoint identified the existing main backend. Its production v4 OAuth credentials passed both token authentication and a production read-only bank lookup. Testing had a different override. The validated main production pair was copied into testing-only SecureStrings; the existing main webhook hash was also copied into testing's separate live hash parameters. No main configuration was changed and no funds moved.

The main app has no v3 hosted-card secret parameter. Live activation still requires that key and matching merchant webhook configuration. `bash scripts/set-testing-flutterwave.sh live-card` prompts only for the missing hosted-card key and preserves the validated OAuth credentials and hashes. Keep key values out of source, chat and logs.
