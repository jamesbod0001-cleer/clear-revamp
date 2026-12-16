# Cleer — friction and readiness review (Phase 3 follow-on)

Reviewed the uploaded source plus the previous Phase 3 overlay. Cleer is the transaction intermediary, not a marketplace. Seller-owned products and conversations remain seller-scoped. The goal is to shorten the path from an existing social sale to a verified, protected transaction without weakening custody, identity, authorization or dispute rules.

## Applying the package
This package contains a cumulative patch against original snapshot commit 449748987c89c9e63d2778200acec1b0c6511c9c and an incremental patch against the exact prior Phase 3 delivery. From a clean copy of the matching baseline, use **one**, not both:
- `git apply --check cleer-frictionless-after-phase3.patch`, then `git apply cleer-frictionless-after-phase3.patch`
- or `git apply --check cleer-frictionless-cumulative.patch`, then `git apply cleer-frictionless-cumulative.patch`

Commits, deployment and live credentials remain the owner's responsibility. Review the diff, use a new branch, deploy to staging/testing, and test with sandbox rails before enabling payment or vendor AI. Overlay files are also included for review; do not copy blindly onto divergent source.

## Confirmed friction and changes
| Journey | Observed failure / friction | Enhancement |
| --- | --- | --- |
| Buyer opens seller payment link | Fixed-price checkout required an extra payment navigation; link button showed a total before optional delivery | Direct to payment review for fixed-price links; delivery-first label; account profile loading is respected before action |
| Buyer on unstable data | Retry after deal creation could create a second deal; fixed-price link could silently change | Stable attempt UUID scoped to initiating buyer and link/listing; exact committed deal resumed; stale displayed link price rejected; no payment authorization implied |
| Seller listing | Retry could repeat product selection or make a second order | Preserve submitted attempt and inputs while screen is mounted; resume checkout; definitive price/quote failures permit a fresh selection |
| Guest entry | Feature was hardcoded off in Flutter and offered to guests over the limit | Compile-time opt-in `CLEER_GUEST_PAY` default false, backend `GUEST_CHECKOUT_ENABLED` default false; eligible signed-out buyers see guest entry first; item/payment fee included in eligibility |
| Guest verification / delivery | No resend or change-number action; quote outage looked like no riders and implicitly selected pickup | Resend through existing throttled API; change phone/address before verification; explicit rider or pickup choice; distinct quote retry; BVN field cleared after verification; selection locked during order retries |
| Guest spending | Sequential writes could partially reserve daily/monthly limits or double-count repeated concurrent attempts | Transactional conditional reservation of one deal marker and all three limits. Same amount/owner resumes; different amount stops. No increase in limits |
| Milestone release | UI showed milestone but failed to send its ID; confirmation available before milestone was resolved | Stage-specific authenticated release, disabled while stage unavailable, retry and duplicate-tap guard; stage net uses fee allocation and transfer calculation |
| Seller payout | Main bank lookup outage silently fell back to newest bank | Fail closed on failed selection read; only genuinely absent choice preserves existing fallback |
| Multi-vendor WhatsApp | Scoped shopper prompts were rigid and an active shop conversation could block natural private commands | Everyday English and Pidgin product and FAQ aliases only after explicit seller scope; linked transaction menu accessible from shop session; no unscoped marketplace search |
| Support | Queue could be shown as an online human, AI labelled instant | Neutral truthful status wording; human handoff remains |
| Configuration / integration | Phase 3 schedule referenced CDK stack before initialization; some defaults redirected testing/staging buyers to production | Stack created before rule; public links and allowed checkout redirect hosts default by branch, not payment rail; local/develop app shares staging host. Explicit overrides retained |

## Boundary and limitations
- Idempotency here protects deal creation for clients supplying a request ID and retaining the attempt in the mounted screen. It does not prove exactly-once money collection, cross-device/restart persistence, or recovery of analytics side effects. Older clients continue to behave as before.
- Guest payment stays disabled by default. Verify identity/SIM swap, OTP, per-transaction/day/month limits, enhanced support, accounting/reconciliation, privacy, hosted Flutterwave behaviour, applicable partner and regulatory approvals, then enable the backend and client flags together in a controlled pilot. Guest hosted-page creation still has an ambiguous provider timeout/retry risk; reconcile/lock pending provider attempts before enabling. No funds were moved by this enhancement.
- Vendor webhook still acknowledges after synchronous processing; production should use durable queued intake, per-conversation ordering, opt-out priority and dead-letter alerting, with Meta retry/replay testing before scaling. This change does not switch on vendor AI.
- App wording additions are English pending localization review. Flutter SDK is unavailable here, so Flutter compile, widget tests, actual device layouts and accessibility remain production gates.
- Config defaults are recommendations for the existing main/testing/staging structure. Verify DNS, app links and actual hosted environment settings. `APP_ENV` must be explicitly set in hosted builds. Review every explicit environment override. No secrets were added.
- Current source also has earlier journey and security audit documents. This targeted pass does not close all findings or certify compliance, uptime, security or production readiness.

## Production acceptance checklist (P0 before public traffic)
1. Build Flutter user/admin apps and backend in clean environment, synthesize CDK, deploy testing stack with payment and vendor features off. Confirm redirects and deep links never cross environments.
2. With two unrelated buyers and two sellers, exercise seller-specific checkout, link and listing retry, new purchase, wrong seller/query, signed and guest authorization, closed link, stale quote, stale product price, account restriction and multi-tenant data boundaries.
3. Verify weak-network recovery (drop response after order commit, retries, restart, expired OTP/quote, returned web app, wrong phone); ensure one order per attempt and no repeated collection. Test actual payment provider pending/success/failure/duplicate/out-of-order callbacks, refund/reconciliation, cart total and delivery adjustments.
4. Confirm funds cannot release before delivery/acceptance conditions, correct milestone and bank, duplicate release, wrong OTP, partial release and disputes. Require authorization for irreversible actions and human handling for exceptions.
5. Rehearse Meta webhook signatures, duplicate events, consent/STOP, timeout, agent handoff, template and queue reliability; payment/delivery notices must never invent successful outcomes.
6. On low-end Android and slow/unstable network, measure time to first response, median / p95 checkout time, retries, abandonment by step, payment failures, delivery quote errors, duplicate deals and disputes. Compare before/after; privacy-safe telemetry only.
7. Pilot with a small known seller cohort; provide a manual fallback, rollback and reconciliation owner before raising limits or traffic. Do not add mandatory monthly subscriptions as part of this change.

## Test evidence
667 shared regression tests passed, 1 additional environment test passed, 1,039 handler regressions passed, and the two new handler scenarios passed (21 cases in their focused run). That is 1,709 distinct covered cases, zero observed failures, using mocked AWS/provider dependencies. The full backend typecheck was started; its status is recorded separately if available. No production deployment, actual WhatsApp conversation, real identity check, courier or payment was exercised.
