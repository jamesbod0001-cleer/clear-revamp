# End-to-end logic review — 13 November 2026

Traced the customer journey in code from sign-up to a completed payout, and every unsuccessful branch. Fixes are local (not committed or deployed). Each fix has a regression test unless marked.

## 1. Sign-up and profile

**Flow.** Phone sign-up uses Cognito `signUp` + SMS code (`cognito-custom-sms` when a real sender is configured). Email sign-up runs server-side in `public-lookup` (`native-email-signup`): Cognito user created with a permanent private password, email verified by Cognito's attribute challenge, session encrypted and expiring. After first sign-in the app calls `clientWrite.syncProfile`, which creates the `User` row from Cognito's verified attributes (never from app input).

**Defects fixed**

| Defect | Effect | Fix |
| --- | --- | --- |
| `syncProfile` only read Cognito when creating the profile. | A phone verified after email sign-up, or a changed email, never reached the profile; the user stayed "unverified" for phone-based invites and rider payouts. | Every sync refreshes phone, email and both verification flags from Cognito (`contactRefresh`). If Cognito can't be read, sign-in continues with the stored profile. |
| The app could write its own `email` and `isEmailVerified`. | Self-awarded +5 trust and notifications/statements sent to an address the user doesn't own. | Write guard: the app may clear the flag but never set it, and can't move a verified flag to a new address. Only `syncProfile` sets them. |
| Email-signup accounts could never verify a phone (SMS trigger threw for `otp_channel=EMAIL`). | Phone verification impossible for those users. | Phone codes go to the phone by SMS; US numbers still gated. *(Fixed in the previous pass; no test.)* |

Phone lookups (`lookupRecipient`, invite notifications) only match verified numbers, so an unverified number copied from Cognito grants nothing.

## 2. Login

**Flow.** `signIn` → Cognito SRP. Unconfirmed accounts get a fresh code and the verify screen. Customers can't enable MFA in the app; staff MFA is in the admin app.

**Defect fixed.** Any other Cognito next step (forced password reset, MFA code, forced new password) was silently ignored, leaving the user on the login screen. A reset now opens the reset flow; other steps show a support message. *(No widget test.)*

## 3. Creating and accepting an agreement

**Flow.** The app creates a `DRAFT` through the write guard (status must be `DRAFT`, initiator must be the caller), then publishes it via `clientWrite.updateAgreement`:

- Seller request (`initiatorRole RECIPIENT`) → `AWAITING_FUNDING`.
- Buyer offer (`SENDER`) → `AWAITING_RECIPIENT`; the seller accepts (`acceptAsSeller`) → `AWAITING_FUNDING` with `payBy` (48 h). If invited by phone, the seller picks their own payout bank on acceptance.
- Counterparty joins by link (`joinAgreement`): phone-locked links require the caller's verified phone; account limits are checked.
- Payment link / storefront listing → server-created agreement for the buyer.

Terms (amount, parties, payout account, fees) lock once the agreement leaves `DRAFT`. Direct GraphQL writes to agreements, milestones and transactions are disabled; all go through `clientWrite`.

**Defects fixed**

| Defect | Effect | Fix |
| --- | --- | --- |
| Payment-link and storefront agreements were created as unaccepted buyer offers. | `assertPayable` refused them (`NOT_ACCEPTED`): **no shared link or listing could ever be paid.** | Created pre-accepted (the published link/listing is the seller's offer) with the normal 48 h pay window. |
| Seller payout lookup used `list({ limit: 1 })` before filtering. | Usually "seller hasn't set up payouts", or an arbitrary account. | `sellerPayoutDestination` reads all pages and picks the seller's newest account. |
| Listing quantity unvalidated. | Zero, negative, fractional or over-stock orders. | Whole number 1–100 and within stock. |
| Joining reassigned the agreement's payout account to whoever joined as seller. | Another user's bank record could be taken over (their payouts then failed as "destination missing"). | Only the creator's placeholder moves; otherwise the agreement asks the seller to choose their own bank. *(No test.)* |
| A named buyer/seller slot could be overwritten by anyone opening the link, and joining didn't check status. | Wrong person takes over the deal; joining a just-cancelled agreement. | Filled slots refuse other callers; the join write requires unchanged status. *(No test.)* |
| Seller acceptance (and its payout-bank write) were unconditional. | Acceptance could revive an agreement the buyer cancelled at the same moment. | Both conditional on `AWAITING_RECIPIENT`. |
| Payment allowed before the seller had a payout account. | Funded deals that could never pay out. | `assertPayable` requires a seller and a real payout account. |

## 4. Payment

**Flow.** The app calls Flutterwave through `flutterwave-proxy`: the request must match the agreement's amount/currency, the buyer's own customer and an `AWAITING_FUNDING` agreement; a durable `Transaction` intent is written before the provider is called. Success is decided only from provider-verified facts — webhook (`charge.completed`, signature-checked, charge re-fetched) or the app's status poll / reconciliation (`refreshCollection`), never from the app. Settlement (`settleFunding`) is conditional and retry-safe: `FUNDED` → `IN_PROGRESS`, first milestone opened, account volume recorded. A second successful charge holds the agreement (`DUPLICATE_COLLECTION`).

**Unsuccessful payments**

| Case | Behaviour |
| --- | --- |
| Charge failed / voided | Transaction `FAILED` / `CANCELLED`; agreement unchanged, buyer can retry. |
| Transfer still pending | Stays pending; never shown as failed or re-requested. |
| Paid after the pay window closed | Agreement stays cancelled; staff refund case. **Fixed:** the buyer is now told it will be refunded. |
| Short, wrong-currency or unmatched charge | **Fixed:** previously logged and dropped (money held with no record). Now one refund case per charge and one message to the buyer; never funds the agreement. |
| Bank-transfer status poll after settlement | **Fixed (previous pass):** the virtual account id is kept so polls still find the payment (prevented a second-payment prompt). |

## 5. Delivery, release and payout

**Flow.** Seller ships (courier with signed quote, own rider, bus, meetup). Proof of delivery — handover code, courier POD, buyer or trusted-person confirmation — starts the inspection window (`startInspection`; meetup releases immediately). After the window, `runAutoRelease` releases only with strong proof (code or buyer confirmation); weak proof is held for staff. The buyer can release early (`releaseFunds`, fresh password/MFA, 2 h cool-off). `process-payouts` (every 5 min) requires a provider-verified charge, a destination owned by the seller in their verified name, the first-payout hold, and an atomic reservation; it retries definite failures up to three times then holds. Transfer webhooks settle to `RELEASED`.

**Defects fixed**

| Defect | Effect | Fix |
| --- | --- | --- |
| Daily sweep advanced past-due agreements without a release time. | Never auto-released; stuck until the buyer acted. | Services get a real review window; conditional move (a dispute raised meanwhile wins). |
| Daily sweep advanced **physical goods** by date alone. | Goods with no proof of shipping could be paid out. | Physical goods are never date-advanced; both sides are reminded. |
| Daily sweep read one unpaginated page. | Agreements/milestones beyond the first page were skipped. | All pages. |
| Seller marking a one-time service complete set no release time. | Seller unpaid forever if the buyer went silent. | Starts the standard review window (milestones already release after 72 h of silence). *(No test.)* |
| Auto-release read one page of delivery events. | Frequent rider GPS updates could hide the buyer's confirmation, blocking a confirmed delivery as weak proof. | All pages. *(No test.)* |
| Milestone auto-advance / silence release were unconditional. | Could overwrite a disputed milestone. | Conditional on the expected status. |
| Weak-proof hold overwrote the hold reason and duplicated cases. | — | Non-overwriting hold; one case per shipment. |

## 6. Cancellation, refunds and disputes

**Flow.** Before payment either side cancels instantly; the sweeper expires unaccepted (72 h) and unpaid (48 h) agreements. After payment: cancel by request and agreement (over ₦50,000 goes to staff review), buyer cancels for non-delivery after the delivery date + 48 h, otherwise a dispute. Refunds run from the `CANCELLED` stream with fee handling by reason, a provider-verified charge, a ceiling against existing payouts, and per-record retries. Disputes hold release, record the previous hold, and restore it when they end.

**Defects fixed**

| Defect | Effect | Fix |
| --- | --- | --- |
| Unanswered cancel request → dispute used unconditional writes, no case id and the legacy `DISPUTE` reason. | Ending that dispute lifted an earlier risk hold; a failed case write couldn't be retried; repeated sweeps could race. | Opened like `disputeAction.open`: one conditional write with the case intent and prior hold, deterministic case id, requester can retry. |
| Agreed-cancellation review overwrote the hold reason; staff rejection cleared all holds. | A risk hold could be lifted by rejecting a cancellation. | Non-overwriting hold; rejection lifts only `CANCEL_REVIEW`. |
| Refund status read one page. | Incomplete refund history. | All pages. *(No test.)* |

## Remaining risks (not fixed in code)

- Real identity provider, courier, SMS/USSD delivery and working Flutterwave sandbox credentials are still needed to exercise real money movement end to end.
- The outflow-reservation index (previous pass) is unit-tested only; verify on testing before production.
- Payments arriving late or short are refunded manually by staff from the case; there is no automatic refund for them.
- Legacy physical-goods flow (seller marks dispatched without a shipment record) still relies on the buyer to release or dispute.
- The data stack template is near CloudFormation's size limit.

## Validation

Backend typecheck; 132 shared + 143 handler tests; 122 customer and 30 admin Flutter tests; analyzers without errors; `git diff --check` clean.
