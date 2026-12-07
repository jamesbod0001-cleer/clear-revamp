# Journey review — 13 November 2026

## Scope and evidence

Testing backend only: customer `testing.cleerpayments.com` and its matching admin environment. Main and merchant-dashboard settings were not changed. No payments, payouts, refunds, OTPs or customer messages were requested. Native QA accounts used suppressed invitations, synthetic contact details and a temporary Cognito client. Staff used actual TOTP enrollment and sign-in. Synthetic agreement states were bootstrapped explicitly; they are not proof of successful funding.

The first completed cloud run passed 25 checks; a second passed the same checks plus an actual WebSocket isolation check (26). This is API-level multi-account testing, not a full authenticated browser/device walkthrough. A corrected focused run passed 10 rider and shared-link checks. Initial rider failures came from fictional numbers rejected by AppSync AWSPhone serialization; rerunning with accepted fictional numbers passed. The initial paused-link assertion also rejected its expected `UNAVAILABLE` error and was corrected. Evidence files are private in `/private/tmp/cleer-journey-review` and contain no passwords or JWTs.

## Journey matrix

| Journey | Evidence | Result / remaining acceptance |
| --- | --- | --- |
| Registration and identity | Existing native-email/signup and identity-policy regressions; real QA Cognito sign-in, required profile attributes and staff TOTP. Local tests cover adulthood, liveness bounds, canonical NIN/BVN linkage, duplicate identity claims and the cumulative PHONE threshold (strictly below ₦10,000). | Real identity provider is `mock` while business environment is `prod`, so verification is unavailable. No real NIN/BVN/liveness/CAC acceptance performed. Suppressed QA account creation does not certify OTP delivery or public signup. |
| Buyer/seller isolation | Actual JWTs: each party reads its agreement; unrelated user cannot read/cancel it or open/read its dispute. | Passed against AWS. |
| Cancellation and refunds | Actual unfunded cancellation and cancellation-options query; local real-handler tests with provider doubles cover refund ownership, funded amount, existing payouts, timeouts and exactly-once requests. | Unfunded cancellation passed. Provider refund acceptance remains blocked; no real charge was created. |
| Disputes | Actual buyer open, correct seller respondent, raiser impersonation denial, seller contest and buyer withdrawal; local attachment ownership tests. | Cloud lifecycle checks passed. Fixed local photo folder mismatch and cross-account attachment acceptance. Actual camera upload, evidence download and staff financial resolution still need acceptance. Dispute-create failure after the agreement hold needs further recovery testing. Dispute opening now stores the case intent with the hold, so a failed case write returns `CASE_RETRY_REQUIRED` with funds held and a retry completes the same case. Withdrawal, respondent acceptance and staff decisions restore the pre-dispute hold instead of clearing it (legacy `DISPUTE`/`LATE_CLAIM` holds are lifted; holds placed by others during the dispute stay). |
| Support and admin | Actual customer creates/sends/escalates a case; outsider cannot inject messages; TOTP-authenticated support staff replies; customers cannot invoke admin views. Staff identities excluded from customer directory. | Passed. WhatsApp support remains disabled/unconfigured, so this certifies in-app support only. |
| Rider fulfillment / live location | Local bearer-link tests cover scoped state, expiry/reassignment, coordinates, throttling, invalid delivery order and terminal-state denial. Controlled public gateway requests verified scoped rider state, a synthetic location update, pickup, buyer shipment visibility, outsider isolation and missing-code refusal. | Deployed API checks passed after correcting the fixture phone format. No courier/SMS provider or physical GPS was exercised. Native phone GPS/background behavior and successful code-confirmed delivery remain untested. |
| Rider payments | Implemented locally (see *Rider payments* below). Backend handler tests cover fee creation, retry idempotency, acceptance minimum, external-rider identity + own-account bank verification, unpaid-pickup refusal, funded booking, release only after code/buyer confirmation, dispute hold and the no-fee path. Headless-browser check of the rider page fee form. | Not deployed. No real identity provider, bank resolution or payout executed; testing still has `FLW_PAYMENTS_READY=false` and a mock identity provider. |
| Shipping / couriers / bus / meetup | Delivery handler tests: signed quote binding (tampered, foreign-agreement, other-seller and expired quotes refused), booking uses the quoted price and addresses only, simultaneous bookings create one shipment, bus waybill/packing-photo and ownership requirements. | Courier selection is `mock` in a prod-mode backend, so no enabled real courier. Quotes are HMAC-signed by the server (30 min, or the provider's expiry if sooner) and the app sends back only the token; editing an address clears prices. Native handover and a real provider booking still need device/provider acceptance. |
| Shared payment links | Actual seller link creation, outsider pause denial and seller pause. Paused-link create returns `UNAVAILABLE`, as required. | The initial test harness classified the expected `UNAVAILABLE` as a failed test; assertion handling corrected. No payment from a shared link was attempted. Public preview and active-link-to-funded-deal acceptance remain separate. |
| Refer & earn | Actual stable code and repeated onboarding; local handler tests verify one referral per account, exactly-once qualification/reward, retry recovery and pending withdrawals. | Onboarding passed. Withdrawal correctly refused while payments are disabled. Real reward withdrawal/settlement not certified. |
| Real-time customer/admin updates | Four actual authenticated AppSync WebSocket subscriptions were acknowledged before inserting a unique synthetic agreement. | Buyer, seller and admin received its LiveChange; outsider did not. This verifies event transport/scoping, not every browser screen's invalidation or reconnect behavior. |
| Payments / reconciliation | Backend provider-double tests cover release authorization, genuine charge ownership/amount, frozen sellers, account-name validation, concurrent payout reservation, timeout reconciliation and refunds. Read-only sandbox OAuth test against stored testing credentials. | Sandbox OAuth returned HTTP 401; no token issued. Testing is configured with live business environment but `FLW_PAYMENTS_READY=false`, hosted cards false. No rails were switched or holds removed. Correct sandbox credentials are required for provider acceptance. |

## Local corrections in this review

- Dispute photos now upload to `disputes/<storage identity>/…`, matching the dispute API.
- Dispute, delivery and support attachments must belong to the caller's storage identity; cross-account paths, traversal, malformed arrays and control characters fail before writes.
- Buyer receipt confirmation preserves an existing release hold.
- Duplicate courier booking rejects an existing active shipment before invoking the external booking API. This guard alone does not resolve simultaneous booking races.
- Explicit incorrect rider SMS references no longer fall back to the rider's sole active shipment.
- Wrong handover guesses use conditional attempt updates, including legacy shipment migration, preventing concurrent guesses from losing attempt counts. Persistence contention fails closed.

These fixes are local and have not been deployed by this review.

## Rider payments

Rules implemented:

- The rider's fee is a separate escrow agreement (`serviceKind: RIDER_DELIVERY`, id `ride-fee-<shipment>`), never deducted from the item amount. Whoever orders the rider (usually the seller) states the fee (minimum ₦100), explicitly accepts it and pays it through the normal agreement payment flow.
- The rider accepts on their expiring link page. A registered rider uses their existing NIN/BUSINESS verification; an external rider verifies NIN or BVN with a selfie on the page (no app install). The payout account must resolve to the verified legal name and cannot belong to another profile; a new account gets the same 24-hour first-payout hold as customers.
- The shipment stays `CREATED` until the fee is funded; pickup is refused by the app, rider page, USSD, SMS and voice until then. Funding moves it to `BOOKED` the next time anyone reads it.
- The fee releases after `CODE_CONFIRMED` or the buyer's `BUYER_CONFIRMED`, and only while the item agreement is not disputed, cancelled or held. Payouts reuse the seller payout path (destination ownership, name check, funding gate).
- Ending a delivery before pickup ends the fee: unpaid fees are cancelled; a paid fee is refunded to the payer as their own choice (`MUTUAL`, payment fee kept). An expired fee no longer blocks cancelling the delivery. The payout sweep applies the same rule when the item agreement is cancelled or the delivery fails or is replaced. After pickup only a dispute on the fee can return it.
- A rider whose delivery was confirmed is paid even if the item is later refunded to the buyer. An open item dispute or hold pauses the fee until it ends.
- `Agreement.serviceKind` is the read-only enum `ServiceKind` (`RIDER_DELIVERY`), verified with the Amplify schema transform.
- Paying through Cleer is optional. A rider on a basic phone cannot accept online, so the seller can assign them without a Cleer fee (previous behaviour: shipment `BOOKED`, rider paid directly).

Operational notes: the rider gateway now needs the identity, `NIN_PEPPER` and Flutterwave secrets (already defined for other functions) and write access to `riders/` in the vault bucket. Fee payout happens on delivery confirmation (confirmed product decision, 13 November 2026), not after the buyer's inspection window.

## Follow-up correctness fixes (13 November 2026, local)

Found by reading the delivery/money paths and a full review of the uncommitted changes. Each has a regression test unless noted.

| Area | Defect | Fix |
| --- | --- | --- |
| Trusted person | Revealed code was written as a legacy shipment hash that `checkHandoverCode` ignores once a keyed record exists, so the rider/seller could never accept it. | Stored through `setHandoverCode` with `HANDOVER_CODE_KEY` (fails closed if the key is missing). |
| Trusted person | Approval released with `autoReleaseBlocked: false`, overriding risk/admin/delivery holds; approval allowed on closed agreements; event source `TRUSTED_PERSON` was not in the enum, so the write failed mid-approval; shipment never confirmed (rider never paid). | Held agreements go to inspection instead of release; closed agreements refused; enum extended; shipment marked `CONFIRMED` with an attributed event that also completes a rider fee. |
| Release holds | Delivery-issue and trusted-person reports overwrote an existing hold reason. | `holdRelease` only places a hold when none exists (treats stored NULL as none). |
| Disputes | Opening failed with `CHANGED` on rows storing an explicit NULL hold. | Condition accepts missing or not-true. |
| Rider fee | Buyer receipt confirmation was refused while the seller's rider fee was unpaid. | Only rider pickup/code entry wait for the fee. |
| Rider fee | Fees counted as completed deals, qualified referrals and earned cashback. | Excluded from deal counting, referral qualification and cashback. |
| Rider fee | Sweep listed every agreement in five statuses each run; one failure could stop all payouts. | `agreementsByServiceKind` index (new GSI), single read per run, per-fee isolation. |
| Courier | Booking could proceed with a CREATED shipment and then fail after the paid booking; a failed shipment write left the slot reserved forever. | Any active shipment refused before booking; failed writes restore the slot or open a booking review. |
| Payments | After settlement the bank-transfer poll looked up `van_…` but `flutterwaveId` had become `chg_…`, so polls returned NOT_FOUND and the app offered transfer again (double-payment risk). | `Transaction.virtualAccountId` keeps the virtual account; the guard matches either. Transfers already settled before deployment don't have it. |
| Payments | Card/OPay charges recorded as USSD. | The payer's declared method corrects the label of its own pending `/charges` row (label only). |
| Refunds | One failing record retried the whole batch, replaying successful records. | Per-record `batchItemFailures`. |
| Payouts/refunds | Every reservation did full-table strongly consistent scans of Payout and Refund. | Reservation ids recorded on the agreement in the same transaction and read by consistent BatchGet; legacy agreements scan once. Untested against real DynamoDB. |
| Email signup | Global 40/day cap hard-coded; per-IP limit keyed on the client-forgeable first `X-Forwarded-For` entry. | `EMAIL_SIGNUP_DAILY_CAP` (default 40, matching Cognito's default sender); IP from the AWS-appended rightmost hop. |
| Phone OTP | Email-signup accounts could never verify a phone (trigger threw for `custom:otp_channel=EMAIL`). | Phone codes go to the phone by SMS (US numbers still gated); no cross-channel fallback. No test. |

Validation: backend typecheck, 130 shared + 134 handler tests, 122 customer and 30 admin Flutter tests, analyzers without errors, and local CDK synthesis with dummy credentials. The data stack template is 884 KB of CloudFormation's 1 MB limit; plan to split or suppress indentation before adding much more.

## Regression validation

- Backend typecheck passed; both backend suites passed: 127 shared tests + 105 handler tests = **232**.
- Customer Flutter suite: **117 passed**.
- New delivery tests cover retained release holds, proof ownership, malformed proof arrays, duplicate booking order and simultaneous wrong-code attempts including legacy hashes.
- Targeted Flutter analysis found no errors; one existing unused-import warning and informational style/deprecation notices remain.
- `git diff --check` passed. No deployment, commit or push was performed.

## Provider readiness and next acceptance gates

**Device and messaging acceptance (reported 13 November 2026):** the product owner reports end-to-end testing of real SMS/USSD delivery and of camera, GPS and biometrics on physical phones. Devices, builds and results were not supplied with the report and are not recorded here. That testing preceded the local rider-payment, rider-fee cancellation and courier-quote changes, which are not deployed; the rider fee page, fee-gated USSD/SMS pickup and the rider selfie capture need the same check after deployment.

Identity, courier and SMS/USSD/voice messaging currently select mocks that are blocked in prod mode. WhatsApp OTP/support and NANP SMS remain disabled. Email signup is enabled, but this run intentionally sent no codes. Invalid sandbox OAuth credentials prevent genuine payment/settlement testing.

Rider assignment no longer depends on messaging: SMS is best-effort, the response reports `notificationSent`, and the requester gets the expiring rider link to copy (and can issue a fresh one with *Share rider link*). Do not remove provider holds merely to make the UI proceed.

After configuring isolated sandbox providers, acceptance should cover successful collection → verified webhook → delivery → inspection/dispute → release/refund → provider reconciliation, with retries and simultaneous actions. Physical-device camera/GPS/biometric and mobile admin support remain required. No claim that every state is defect-free is justified by these checks.

WebSocket test handshake follows [AWS AppSync's documented protocol](https://docs.aws.amazon.com/appsync/latest/devguide/real-time-websocket-client.html).

## Cleanup

Final independent audit confirmed **zero run-owned database records, zero QA Cognito accounts and zero temporary app clients**. Asynchronous stream records were included in cleanup. Main was untouched; no real money or external messages were sent. Final cloud evidence: `qa_journey_d4d8bc893d28-results.json` (26/26) and `qa_journey_1121c5388d11-results.json` (10/10); final cleanup evidence: `cleanup-audit.json`, all under the private evidence directory above.
