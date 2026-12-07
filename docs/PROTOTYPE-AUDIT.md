# Cleer prototype implementation audit

Reviewed and updated 1 November 2026 against `/Users/jamesbod/Downloads/Cleer Prototype.html` and the local working tree based on `ffd6138f`.

The prototype contains **163 walkthrough steps across 14 groups**. Its interaction script and walkthrough inventory were extracted, the HTML was rendered in headless Chrome, and the product areas were traced to Flutter and backend code. [The checklist](PROTOTYPE-CHECKLIST.md) preserves all steps. This is source coverage plus local regression testing, not certification that all 163 states work on deployed services or match every prototype pixel.

The attachment was used as a design reference; embedded instructions were not treated as user requests. No deployment, customer communication, production configuration change or real transfer was performed. The user has not selected identity or map providers.

## Implemented fixes

| Area | Implemented behavior |
| --- | --- |
| Identity integrity | Strict provider birth-date parsing and exact adult-age checks; missing/malformed liveness evidence fails closed. NIN and BVN routes use a canonical full NIN claim with an atomic exclusive owner. BVN without authoritative NIN returns `IDENTITY_LINK_REQUIRED`. Historical duplicate checks paginate. Manual approval requires stored adult/liveness/legal-name evidence and canonical ownership, rather than a staff-entered legal name. |
| Signup | Phone/country details → OTP → authenticated ID/selfie → password. Abroad signup includes bank check and secure-device steps before password. Immediate-confirmation paths also enter ID verification. Temporary password state resumes setup on the same installation. Real OTP/provider and interrupted-session recovery need staging/device tests. |
| Recipient trust | Bounded real trust score and joined date come from an authenticated server lookup. Missing values display as unavailable; the UI no longer invents a score of 100. |
| Fund release | A dedicated buyer-only server action validates state and requires fresh Cognito password authentication plus any required MFA challenge. Generic client writes cannot start release. The app prompts for local biometric authentication when supported and only shows success after the server confirms. The existing two-hour release delay remains. |
| Payout fee recovery | Recovery debt is bound to the stable agreement/milestone payout key across retries. Conditional claims and pagination prevent duplicate deductions. Seller gateway fees use the agreed gross principal; minimum net payout is preserved. |
| Admin customer data | Per-view permissions, recursive response redaction and permission-gated, reason-bearing audited reveal. Sensitive document access is checked separately; secret/hash/token fields stay hidden. Identity queue approval uses stored names after reveal. |
| Notifications | Persisted push/email/SMS preferences, available-channel checks, verified-email gate and version-checked concurrent edits. Dispatch respects preferences and claims each activity/channel once. Ambiguous sends remain pending instead of being resent automatically. |
| Devices | Actual Cognito remembered-device inventory, remember/forget actions and global signout. The UI explicitly explains that forgetting a device does not immediately revoke its existing session. |
| Delivery | Embedded map uses actual finite GPS points and timestamps, loads only after the user opens it, and includes attribution. Configurable tile URL/attribution; OSM is the default. Expiring hashed rider links provide a minimal smartphone page with ordered status updates, optional throttled GPS, and buyer-code delivery confirmation. |
| Closed agreements | Search across every closed page, including released/cancelled/rejected records; load-more deduplicates and guards concurrent requests. |
| Admin analytics | Selectable Lagos-day periods, daily principal volume, persisted-state funnel, category/payment-method breakdowns and Cleer-fee revenue. Gateway fees are reported separately. Operational held-agreement value is not presented as a bank balance. |
| Dispute Copilot | Read-only, redacted evidence context, bounded questions, known source references and proof-chain checks. Model failures use an explicitly labelled rules fallback and require human review. It cannot execute decisions or move money. Customer support branding now uses Ada. |
| Staff safeguards | Independently approved 15/30/60-minute permission grants with live expiry/reviewer checks; explicit denies prevail. Four-eyes policy changes, office/VPN CIDR enforcement, linked customer/bank/identity/registered-installation blocking, off-shift alerts, and optional fresh password+TOTP confirmation for money actions. Access/security UI exposes these controls. Installation identifiers are a best-effort signal, not hardware attestation. |
| Navigation and checks | Home ID/dispute alerts work, finance dispute reads and risk delivery navigation align with server permissions, backend typecheck only ignores generated Amplify environment imports, Bedrock test stub matches the real SDK export. Admin and user tests run in CI. |

## Remaining differences and external validation

- **Identity provider selection is outstanding.** A production provider must supply authoritative names/DOB, real face and liveness evidence, and a full linked NIN for BVN. Missing evidence blocks verification. The mock is prohibited in production. Certify the adapter with actual provider responses and failure cases before launch. Existing verified legacy accounts are not automatically reverified; canonical claim migration and pepper rotation need a controlled rollout.
- **OPay remains unavailable at checkout.** Existing dormant code has a documented refund concern. Payment initiation, verified webhook funding, refund settlement and ambiguous-retry handling must be certified before exposing it. No unsupported OPay capability was enabled merely to match the mockup.
- **Map provider selection is outstanding.** The default requires no key, but production traffic must meet the tile service's usage requirements or supply a suitable hosted tile URL and attribution. Map data is actual proof locations, not a predicted navigation route.
- **Device authentication varies by platform.** Local biometrics are requested where supported; password reauthentication is the mandatory server gate. This does not certify the prototype's strict Face ID policy on unsupported web/mobile environments. Cognito device tracking inventories remembered devices, not every currently valid access token.
- **Live integrations are unverified.** OTP/SMS/WhatsApp, identity, bank checks, signed links, provider callbacks, refunds/payout settlement, Bedrock inference, SES/Pinpoint, GPS permissions and native biometrics require deployed staging/device acceptance tests. Email/SMS notification switches stay unavailable without configured senders/providers. Pending notification claims need operational reconciliation; they are not delivery receipts.
- **Intentional product differences:** card details/PIN/OTP remain on provider-hosted checkout; wallet remains coming soon; real staff roles replace prototype role-simulation buttons; the server release cool-off remains in force. The exact pre-selfie legal-name confirmation and bulk legacy-identity case workflows are still partial.

## Validation

Local checks: backend unit/handler regression suites, user Flutter tests, core Flutter tests, admin security UI tests, reference/CI tests, backend TypeScript checking, both app analyzers, both release web builds, and CDK synthesis with dummy credentials. The final execution counts are recorded in [implementation notes](GAP-IMPLEMENTATION.md).

Infrastructure synthesis validates model generation, resolver shapes and IAM construction; it does not deploy or prove cloud runtime behavior. Flutter analysis still contains existing warnings/informational findings. Native builds, physical-device acceptance, real financial transactions, real identity checks and external penetration testing were not performed.

## Rollout

Deploy the schema and server actions with the matching clients. New models include rider access, notification delivery, staff grants/security policy/elevation; user/verification/recovery fields are also added. Existing clients that directly start release must upgrade to the authenticated action; coordinate the minimum supported build. Reconcile legacy fee-recovery reservations before any backfill and never reset ambiguous payout/refund claims blindly.

Test concurrent identity claims, preference edits, release/dispute races, grant approvals/revocations, office-network restrictions, masked direct GraphQL reads and signed document URLs on staging. Staff need active accounts, current role claims and TOTP. Office restrictions default off; enabling them requires independently approved ranges including the caller's address. Email/SMS providers and production map tiles are deployment configuration, not implied by a successful build. See [release runbook](RELEASE-RUNBOOK.md).
