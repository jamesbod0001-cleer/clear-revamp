# Application quality review — 12 November 2026

## Scope and boundaries

Local review of the customer app, admin app, shared business rules, API synchronization, backend handlers and existing prototype coverage. This supplements `PROTOTYPE-AUDIT.md`; it does not certify every possible state, external service or physical device.

During the local review, no deployment, main-environment change, secret change, merchant-dashboard change, customer account creation, external message or real financial transaction was performed. A subsequent authorized testing deployment is recorded below. Existing sandbox credentials remain untouched. The deployed payment mode was not inspected or changed during this review.

## Improvements made

| Area | Change |
| --- | --- |
| Signup and login | Approved international-signup and login designs; searchable country selector including Nigeria; email login; consistent country-prefixed identifiers and verification routing. Signup and login now share one normalizer, including preservation of Italy’s significant leading zero. |
| Authentication recovery | Failed sign-in and signup retain form state; login preserves the country selector during requests; repeated login submissions are blocked; password recovery supports international identifiers and retains its code/password across loading. Unexpected errors receive customer-safe messages. |
| Agreement creation | Successful creation uses the captured form state after loading. Service failures preserve inputs for retry instead of crashing or silently losing the draft. |
| Agreement acceptance | Joining, accepting and declining retain agreement context across loading. Concurrent submissions are guarded. Recoverable errors have an explicit retry view; locked-link handling remains distinct. |
| Payment commands | Checkout retains agreement/payment state during charge and verification requests. Inner charge failures propagate to the payment command; retry controls can recover without a null-state crash. Simulated bank-transfer and USSD commands are covered by regression tests. |
| Payment uncertainty | A bank transfer still pending or unknown after polling remains pending. A timeout does not mark it failed. Failure copy no longer guarantees no debit occurred; users are directed to check status before paying again. |
| Payment cancellation | Cleanup sees the original payment method before the UI switches to the failure step. |
| Delivery and packaging | Packaging uploads retain selected image state during loading; delivery forms retain context for retry; successful upload, share, skip and confirmation actions stop loading without depending on an immediate stream update. |
| Error screens | Creation, acceptance and checkout handle loading/error states before building child widgets that require loaded records. Shared retry UI uses customer-safe error text. |
| Developer checks | `npm test` runs backend type checking and regression suites instead of the placeholder failure command. |

## Validation

| Check | Result |
| --- | --- |
| Customer Flutter tests | 95 passed, including signup/login previews, auth retries, agreement/checkout/delivery regressions, activity navigation, account limits and existing screens. |
| Admin Flutter tests | 19 passed: API decoding, security UI, MFA gates and live updates. |
| Shared core tests | 12 passed. |
| Shared API tests | 3 passed: refresh coalescing, reconciliation and recovery. |
| Backend shared tests | 94 passed. |
| Backend handler tests | 85 passed. |
| Backend type check and default `npm test` | Passed. |
| Whole-app static analysis baseline before Ava follow-up | No errors. Customer: 26 warnings and 214 informational findings; admin: 2 warnings and 5 informational findings. Existing cleanup/deprecation findings remain. |
| Release builds | Customer and admin release web builds both passed. |

The tests use isolated providers and synthetic records. They verify local behavior, not actual bank settlement, identity-provider responses or message delivery.

## Remaining acceptance work

1. Deploy matching clients/backend only when separately requested, then exercise signup, login and password recovery using controlled Nigerian/international accounts. Confirm actual code destination, expired/wrong code behavior, duplicate aliases and interrupted-session recovery.
2. Select and certify the identity adapter. Authoritative identity/liveness checks cannot be declared operational from mocked tests; required evidence must continue to fail closed.
3. Test provider-authorized sandbox collections, signed callbacks, delayed/duplicate callbacks, refunds, payouts and referral withdrawal outcomes. Keep real-money initiation held where notification/reconciliation setup is unverified. Do not change main or the merchant webhook as part of this local review.
4. Confirm buyer/seller/rider/admin updates across independent browser/device sessions and reconnection, including simultaneous acceptance, disputes and releases.
5. Exercise native biometrics, camera/photo uploads, GPS permissions, deep links, push notifications and accessibility with real devices. *Biometrics, camera and GPS on real phones, and real SMS/USSD delivery, reported tested end to end by the product owner on 13 November 2026; deep links, push notifications and accessibility not covered by that report.* Responsive Flutter screenshots do not certify Safari/Chrome or native platform behavior.
6. Complete the remaining lint cleanup and assess the chosen map service's deployment requirements. Wallet functionality remains disabled; OPay remains hidden; optional hosted cards must not be advertised without their configuration.
7. Confirm safeguarding, provider approvals, operational reconciliation and the contractual role described in `ESCROW-MONEY-FLOW-BRIEF.md` before representing the product as a licensed escrow service.

Known operational/provider dependencies are listed rather than replaced with simulated success. Passing tests and builds are necessary evidence, not a promise that the entire application works perfectly in every deployed condition.

## Ava agent follow-up

Ada has been renamed to Ava in the customer/admin interfaces, generated copy, support replies and model identity. Historical AI sender labels are normalized without changing human names. Agreement drafting, seller listing drafting, operations and risk assistants are connected to their screens alongside support and the strengthened dispute copilot. See [Ava implementation and rollout notes](AVA-AGENTS.md).

The latest counts above include AI privacy/permission checks, concurrent request budgets, review-before-apply controls, explicit-only staff inference, unavailable-model behavior, duplicate chat reply reconciliation and partial dispute context. Both updated release web builds and local schema synthesis passed. Ava component analysis reported no errors; informational style findings remain. These checks used mocked model responses and dummy synthesis credentials, with no deployment or live Bedrock invocation.

## Risk learning follow-up

Implemented a manual shadow-rule assessment and outcome-review workflow in Admin → Risk. Immutable snapshots record review priorities and explanations; resolved cases require evidence and a separate reviewer before becoming eligible for offline dataset preparation. Corrected or reopened cases invalidate stale outcomes. Ava can explain bounded rule snapshots. No trained model, automatic restrictions, payment decisions, or cloud changes are enabled. See [Risk learning workflow and limitations](RISK-LEARNING.md).

Validation: 86 shared backend tests and 69 handler tests pass with backend type checking; 19 admin tests pass, including the unresolved-case outcome gate. Targeted admin analysis reports no issues. The updated admin release web build and local CDK synthesis with dummy credentials pass. Customer sources were unchanged in this follow-up; their previous 89-test and release-build results remain the latest customer validation. These are local checks, not deployed acceptance tests.

## Payment integrity follow-up

Reviewed collection initiation, provider verification, escrow state transitions, release, milestone payouts, refunds, duplicate/late events, account limits and recovery. Fixed early-callback/lost-response collection tracking, partial settlement retries, direct mutation permissions, proxy ownership checks, competing payout/refund reservations, stale status downgrades, partial-refund matching, late refund requests, old pending reconciliation and checkout confirmation races. Atomic payout reservation also checks the seller's current frozen/closed status and bank-change hold. See [Payment processing review and acceptance requirements](PAYMENT-PROCESSING-REVIEW.md).

Final local checks: 94 shared backend tests + 85 handler tests (179 total), backend type checking, 90 customer tests and 19 admin tests pass. Customer/admin release web builds and the final local infrastructure synthesis with dummy credentials pass. Targeted checkout analysis reports no errors or warnings and three informational style findings. No AWS transactions, provider requests with merchant credentials, real funds or deployed acceptance tests were executed. Matching backend/frontend rollout, actual AWS reservation checks, provider settlement/fee confirmation and sandbox scenario testing remain required before claiming production readiness.

## Testing deployment

The subsequent international signup repair passed 181 backend tests and 95 customer tests and was deployed in customer job 31/admin job 9. Both artifacts and the testing backend were verified. Public customer signup is enabled, but US/Canada signup remains blocked pending correction and approval of the AWS SMS registration. See [OTP signup findings and remaining activation steps](OTP-SIGNUP-REVIEW.md).

The reviewed changes were deployed to the existing testing backend and both testing web branches on 12 November 2026 (America/Chicago). Backend status is UPDATE_COMPLETE; final hosting jobs are customer 30 and admin 8, both SUCCEED. Published artifacts match the fresh release builds. Payment initiation remains disabled and main, merchant credentials, dashboard settings and shared hosting rules were preserved. Twelve smoke checks pass; the iOS association URL still redirects and needs a separately scoped hosting-rule decision. See [deployment evidence and remaining check](DEPLOYMENT-TESTING-2026-11-12.md).

## US SMS registration follow-up · 13 November 2026

The SMS consent dialog and public policy pages are deployed to testing (customer job 32/admin job 10); the testing backend is UPDATE_COMPLETE. Validation passed 183 backend tests and 98 customer tests, with both web builds passing. Public policies were checked without login and rendered at mobile/desktop widths. Registration version 4 was submitted to AWS at 00:18 America/Chicago with corrected Nigerian company information, policy URLs, digital consent description and new screenshot; AWS subsequently reported REVIEWING. Submission is not approval: US SMS remains disabled pending review and controlled delivery/consent/STOP/HELP acceptance checks. Automatic email-only signup was not added or claimed. See [registration evidence and remaining activation checks](SMS-REGISTRATION-CORRECTIONS.md).

International signup UI follow-up: testing customer job 33 is deployed and verified, with 100 passing customer tests and a passing release build. Policy links now sit in a compact footer, the country selector is beside the phone field, and blocked destinations get an availability check plus sign-in/support actions. Refresh retains input. AWS SMS version 4 remains REVIEWING; US signup has not been enabled. Backend, main, admin and payment settings were unchanged in this follow-up.

## Email signup follow-up · 13 November 2026

International signup on testing now defaults to independently verified email, so pending US SMS activation does not block account creation. Phone verification remains false until phone ownership is proved; phone-based agreement claims require that proof. WhatsApp remains unavailable pending provider configuration. SMS terms/privacy remain at the bottom of the signup page.

Testing backend deployment completed and customer hosting job **34** succeeded. **199 backend tests** and **104 customer tests** passed; release web build passed. Analysis has no errors, with existing warning/style findings remaining. Deployed checks cover expired sessions, native contact proof, profile creation and encryption; no real email/OTP delivery was exercised. Temporary isolated test identities/profile were removed. Admin job 10 and feature job 104 were preserved; payment initiation and US SMS remain held. See [EMAIL-SIGNUP.md](EMAIL-SIGNUP.md).

## WhatsApp staff inbox follow-up · 13 November 2026

Testing admin hosting job **11** publishes separate in-app/WhatsApp support queues, phone drawer navigation, text replies, delivery labels and no-message resolution. A signed, account-scoped webhook and transactional message handling are deployed to the testing backend. All WhatsApp flags remain false pending secure Meta setup and controlled cutover; the existing WhatsApp Business phone account was not changed.

Validation: **217 backend tests**, **25 admin tests**, **6 offline setup-tool tests**, backend type checks and admin release build passed. Targeted admin analysis reported no issues. Real testing DynamoDB checks passed for concurrency, deduplication, receipt ordering and idempotent replies; isolated fixtures were deleted and the provider was stubbed. Deployed webhook hold and exact hosted JavaScript hash were verified. No real WhatsApp OTP/support message was sent. Media attachments, existing phone-app history import and actual handset acceptance are outside this rollout. See [WHATSAPP-DIRECT-META.md](WHATSAPP-DIRECT-META.md).

## Admin/customer data visibility follow-up · 13 November 2026

Testing admin hosting **job 12** adds an explicit All time Overview default and complete, error-checked Transactions queries with count/clear-filter controls. The original seven-day Overview filter excluded all six existing testing agreements. The Transactions server already returned six rows; its separate pagination/error gap and phone layout were improved without assuming that was the cause of the reported browser state.

Deployed read-only checks now show six agreements in default Overview and Transactions, and three customer profiles. The same agreement IDs were preserved. There are no payment records, so payment volume correctly remains zero. **221 backend tests**, **28 admin tests**, backend type checks and the admin release build passed. Customer/main/feature hosting and all payment/messaging holds were preserved. See [ADMIN-DATA-VISIBILITY.md](ADMIN-DATA-VISIBILITY.md) for evidence and the browser-validation limit.

### Customer registration and journey visibility — 13 November 2026

Added a permission-gated Customers directory and journey view, current native-registration/profile join, separate email/phone proof, incomplete-registration stages, staff exclusion, masked search results and audited contact reveal. Related agreements, payment/delivery/dispute/refund/payout statuses, referrals, in-app support and recorded transitions link to the existing operational tools. Authorized support agents can create an audited, idempotent in-app case without automatically sending a message. This does not reconstruct historical OTP attempts or import phone-app WhatsApp conversations. See `CUSTOMER-JOURNEY-ADMIN.md` for scope, permissions and deployment state.

Customer journey tools published to testing on 13 November 2026 (admin hosting job 13). Verified 11 registrations (3 profiles, 8 contact-pending), all 11 journey queries, staff exclusion and the published JavaScript hash. Payment/messaging holds and other hosting branches are unchanged.

## Customer walkthrough follow-up — 13 November 2026

Reviewed deployed testing onboarding/login/signup and guest home, activity, agreements and profile in isolated Chrome. Fixed direct public URLs losing their destination during auth startup, email verification null-state/retry/disposal failures, sign-out device-token cleanup and failed-request loading recovery, payment-link error/active-count presentation, referral retry/blank-name rendering and the Sentry script CSP mismatch. The final browser pass additionally reproduced preview activity details requesting private data; preview details now use sample records and preview timelines skip private mark-read mutations.

Validation: 117 customer tests pass, the final testing release web build succeeds, targeted authentication analysis has no errors/warnings (style infos remain), and activity analysis has no findings. Actual router tests cover startup, repository-backed tests cover sign-out recovery and screen tests cover email/read failures and zero private calls in preview activity. No deployment, real OTP submission, external message or real-money transaction occurred during this follow-up. Full evidence and remaining controlled-account/device checks are in `CUSTOMER-APP-WALKTHROUGH.md`.

The customer walkthrough also removed a hardcoded two-hour release promise from the agreement timeline and now distinguishes pending inspection from confirmed inspection. Final customer suite remains 117 passing tests and the final web release build passes. Changes remain local.

### Dedicated journeys and controlled account testing — 13 November 2026

See [JOURNEY-BY-JOURNEY-REVIEW.md](JOURNEY-BY-JOURNEY-REVIEW.md) for the buyer/seller/admin isolation and lifecycle results, real-time delivery, rider/link tests and provider blockers. Current regression checks: 232 backend tests and 117 customer Flutter tests pass. These fixes remain local. Actual identity/courier/messaging providers are not ready, sandbox payment credentials return HTTP 401, and rider payments have no implemented settlement model; this is not full provider acceptance.
