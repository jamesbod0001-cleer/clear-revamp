# Testing deployment — 13 November 2026

## Published

- Customer: https://testing.cleerpayments.com — Amplify hosting job **36**, SUCCEED.
- Admin: https://testing-admin.d29iuwfag2smf7.amplifyapp.com — job **15**, SUCCEED.
- Backend: `amplify-d13yzvq5dhw2v2-testing-branch-8a7e7bcb99`, UPDATE_COMPLETE.
- Deployed bundles' SHA-256 hashes match the reviewed customer/admin release builds. Other hosting branches retain their previous active job IDs.

Main, feature hosting, merchant-dashboard configuration and payment credentials were not changed. The existing testing business environment and provider settings were preserved, including disabled payment initiation, hosted cards, WhatsApp and NANP SMS. The disabled WhatsApp endpoint still returns HTTP 503; email signup remains enabled. This deployment does not activate real-money payments or certify external provider delivery.

## Review and corrections

Reviewed the completed customer-journey/rider work and its integration with existing money processing. Added targeted corrections before publishing:

1. Payout reservations now enforce `autoReleaseBlocked` in the final atomic database transaction, not only in an earlier sweep read. Rider payouts also condition-check the linked item agreement's current hold/state and shipment/payee/payer binding.
2. External-rider bank setup persists its first-payout cooling hold before creating the payout destination; a failed hold write cannot leave an immediately payable bank record. Verification audit data persists before profile promotion, and face-match scores have a declared schema field.
3. Dispute decisions and withdrawals condition-check the hold snapshot so a concurrent staff hold wins. Legacy disputes without reliable prior-hold tracking retain a review hold instead of silently clearing unknown earlier restrictions.
4. Registered verified riders can be selected using their verified phone number without requiring customers to enter an internal account ID.
5. Rider-fee agreements now have a recognized domain category, preserved on round trips and displayed as a service. Previously `RIDER_DELIVERY` caused category parsing to throw when opening agreements or checkout.

A stale CDK reader marker from an exited process stopped the first deployment attempt before AWS updates. The subsequent deployment succeeded. No running deployment was terminated.

## Verification

- Backend typecheck and **284 tests passed** (134 shared + 150 handler tests).
- Customer Flutter: **123 tests passed**; admin Flutter: **30 passed**.
- Both release web builds passed. The customer build reports existing optional WebAssembly incompatibilities; the published build uses JavaScript.
- **35 post-deployment AWS checks passed** with suppressed QA Cognito accounts, an actual TOTP-enrolled support identity and synthetic records. Coverage includes buyer/seller/admin real-time event scope, cancellation, dispute responses/withdrawal, support escalation/reply, referrals, requester-funded separate rider escrow, fee privacy, unpaid pickup refusal, manual rider-link fallback and cancellation.
- No charge, payout, refund, external SMS or customer email was requested by these checks. Synthetic agreement states do not demonstrate genuine provider funding.
- Browser smoke checks passed for deployed customer login, international signup and admin login, with zero JavaScript exceptions. The isolated browser was closed afterward.
- `git diff --check` passed.

Private deployment evidence is under `/private/tmp/cleer-review-deploy`; QA evidence is `/private/tmp/cleer-journey-review/qa_journey_e75d8b3b65ce-results.json`. No passwords, JWTs or API secret values are included in the reports. Code remains in the existing uncommitted workspace; no GitHub push was performed.

## Remaining provider acceptance

Real identity/liveness, courier, messaging and working isolated payment-provider configuration are still required for provider acceptance. External riders must pass the configured identity and bank-name checks before accepting a payable fee; pickup waits for fee funding, and payout waits for delivery proof and applicable holds. Deployment alone does not make these integrations operational.

## Cleanup

All 5 suppressed QA accounts, the temporary Cognito client and the run-owned records were removed. The independent final audit found **zero remaining QA accounts, clients or database records**. Deployment and verification are complete.
