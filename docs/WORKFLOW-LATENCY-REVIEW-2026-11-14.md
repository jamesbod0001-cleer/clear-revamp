# Workflow and loading review — 14 November 2026

## Confirmed fixes

- Agreement, activity, bank-account and performance providers now depend on the signed-in account ID rather than every profile update. Profile edits no longer tear down and recreate these reads and subscriptions; account changes and sign-out still reload or clear them.
- Saved payment methods reload only when the account or saved method IDs change. A failed provider lookup is no longer treated as proof that no saved method exists.
- Checkout no longer waits for saved payment methods before displaying independent payment choices. Saved-method-specific actions still await the lookup and surface failures before creating another method. Opay initialization keeps its busy guard and preserves errors for recovery.
- Periodic refresh skips ticks while a read is already running, preventing slow connections from creating a continuous follow-up loop. Explicit real-time events still coalesce into a fresh follow-up read. Foreground/watch lifecycle handling remains intact.
- Protected-balance milestone reads start concurrently. Agreements awaiting acceptance or payment are excluded; only funded/in-progress/release/disputed statuses contribute. Pending agreements are not evidence of held money.
- Agreement/history sorting copies its input rather than mutating API/cache-owned lists and handles absent timestamps. An immutable empty list previously caused a screen failure.
- Removing a payout bank preserves other destinations with the same account number at a different bank by matching the full bank/account key.

## Journey coverage

| Workflow | Review and verification |
| --- | --- |
| Signup, login, email/phone verification, password recovery | Existing customer auth/session/OTP/navigation regressions passed. Provider delivery was not exercised. |
| Home, activity and transaction lists | Account-ID dependency, action ownership, detail navigation and stable refresh checks passed. |
| Agreement creation, sharing, acceptance and reminders | Existing acceptance/link/checkout/reminder regressions passed. No real customer agreements were modified. |
| Bank accounts and checkout | Bank form/error recovery, saved methods, nonblocking checkout and account isolation checked. |
| Funding, release, cancellation, refunds and disputes | Customer regression checks passed. Existing backend money-flow checks were reviewed; no backend changes or money movements were made in this pass. |
| Delivery, rider fees and tracking | Existing customer delivery/rider regressions passed; real courier/identity integrations were not contacted. |
| Support, Ava and referrals | Existing loading/error, safe-action and layout regressions passed. |
| Admin and shared refresh | Admin regression suite and shared refresh controller tests passed. Admin hosting was not redeployed. |
| Notifications | Message/permission behaviour from the preceding review preserved. Cognito authentication sender branding remains pending SES production access. |

## Evidence

All 150 customer tests, 30 admin tests and 10 shared API tests passed. New targeted tests show one agreement read after a profile-only edit, a new read after an account switch, cleared data on sign-out, saved-method reads only for changed account/IDs, concurrent milestone reads and checkout rendering before a deferred saved-method lookup resolves. The slow-poll test retains one in-flight read across multiple timer ticks and waits for the next tick after completion; explicit event follow-up tests still pass.

These are controlled regressions and structural request-count/concurrency checks, not measured production latency benchmarks or proof that every external provider is operational. Testing remains the deployment target. Main, admin hosting, payment readiness, messaging readiness, and customer financial records are unchanged.

Deployment verified: customer testing hosting job 44 succeeded; published JavaScript SHA-256 matched the tested build. Main and admin hosting branches were unchanged. No backend deployment or provider-setting changes were required.
