# Testing deployment — 13/14 November 2026

Deployed the working tree on `merge-cleer-full` (uncommitted) to testing only. Main and the feature branch were not deployed.

| Component | Result |
| --- | --- |
| Backend | app `d13yzvq5dhw2v2`, branch `testing`, stack `amplify-d13yzvq5dhw2v2-testing-branch-8a7e7bcb99` — `UPDATE_COMPLETE` (790 s) |
| Customer web | hosting app `d29iuwfag2smf7`, branch `testing`, job `35` — `SUCCEED`; https://testing.cleerpayments.com |
| Admin web | branch `testing-admin`, job `14` — `SUCCEED`; https://testing-admin.d29iuwfag2smf7.amplifyapp.com |
| Published `main.dart.js` | both match the local release builds (customer `d5ca80b25630edb6…`, admin `892f094c7271610b…`) |

## Configuration preserved

Before deploying, the deploy-time settings of all 48 testing functions were read and exported unchanged (41 settings), so defaults could not replace them. After deploying, none had changed. Testing remains on live payment rails with initiation held (`AMPLIFY_DATA_BUSINESS_ENV=prod`, `FLW_PAYMENTS_READY=false`, hosted cards off); email signup enabled; identity, messaging and courier providers still `mock` (blocked in prod mode, so rider identity checks and courier booking stay unavailable on testing). The live-credential preflight passed (read-only). New setting `EMAIL_SIGNUP_DAILY_CAP` uses its default of 40.

## Included

Everything recorded in `JOURNEY-BY-JOURNEY-REVIEW.md` (rider payments, courier quote binding, dispute/hold fixes, follow-up correctness fixes), `END-TO-END-LOGIC-REVIEW.md`, and the Ava handover fix in `AVA-AGENTS.md`. New Agreement index `agreementsByServiceKindAndStatus` is `ACTIVE`.

## Checks

Before deploying: backend typecheck, 132 shared + 147 handler tests, 122 customer and 30 admin Flutter tests. After deploying, the smoke suite passed 12 of 13 checks. The failing check is the known iOS association redirect (HTTP 301) recorded on 12 November; it needs a shared hosting rule and is unrelated to this release.

## Not yet verified live

Authenticated journeys after this deploy: a real Ava reply (the stuck thread `095ab4cb` should now get Ava on its next message), rider fee acceptance, signed courier booking, payment-link checkout and refund paths. No payment, message or customer record was created during deployment.
