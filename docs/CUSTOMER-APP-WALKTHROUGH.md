# Customer app walkthrough — 13 November 2026

## Scope

Reviewed the deployed testing app in an isolated Chrome profile and the local customer codebase, then verified fixes in a locally served release build. No production change, real payment, signup submission, external message or customer account mutation was made. These fixes are local; testing hosting has not been updated by this walkthrough.

## Findings and fixes

| Journey | Reproduced issue or source finding | Correction |
| --- | --- | --- |
| Direct login and international signup links | Fresh visits to `/login` and `/signup/abroad` redirected to onboarding during authentication startup. Reproduced in deployed Chrome. | Preserve public routes while resolving authentication; browser-confirmed in the local release and covered by actual-router tests. |
| Profile email verification | Confirmation/change-email cleared AsyncValue state and then dereferenced it. An initial delivery failure also dereferenced missing state in the screen. | Capture and retain delivery details across loading/errors; show initial retry and recoverable inline errors; validate six-digit codes, block concurrent requests and retain the pending operation when leaving the screen. |
| Resending or changing email | Resend failures escaped to the caller; stale verification state survived screen closure; email change accepted invalid/empty entries. | Guard resends, retain the current destination, reset the provider on screen closure, validate the new email and clear the old code after a successful resend. Wrong/expired codes use existing localized authentication messages. |
| Add email | Update failure left the form without visible error feedback. | Show the localized authentication error while preserving the entered address. |
| Sign out | Device identity was read after loading cleared the state, skipping push-token cleanup. Failed/thrown sign-out could leave authentication loading indefinitely. | Capture the identity first, restore prior auth state on failure and keep the logout operation alive across navigation. Three repository-backed tests cover success, failure and thrown exceptions. |
| Payment links | Failed/loading reads were represented as an empty list and zero totals; “Active links” included paused links. | Show loading or an explicit retry view; count active links only. Read-failure/retry widget test uses active and paused fixtures. |
| Referrals | A failed request had no retry action; a blank referred name could fail when rendering its first character. | Add retry and a safe blank-name avatar. |
| Preview activity | Tapping a sample activity attempted an authenticated private lookup and showed a loading/error screen. Opening the preview timeline also attempted a private mark-read mutation. | Resolve preview detail records locally from sample data and skip mark-read mutations in preview; two screen tests assert zero private API calls. |
| Agreement timeline | The pending inspection step claimed the buyer had already inspected the goods, and release copy promised a fixed two hours independently of the actual deadline. | Show pending inspection wording until the release transition exists and remove the unsupported fixed release-time promise. |
| Browser diagnostics | Deployed CSP blocked the app's configured Sentry browser bundle. | Allow the exact `browser.sentry-cdn.com` script origin. Fresh local browser capture shows no CSP violation or JavaScript exception. Reporting configuration, PII exclusion and disabled replay remain unchanged. |

## Validation

- Existing customer test baseline: 104 passed.
- Final customer suite: **117 passed**, including new email recovery, sign-out, startup routing and failed-read cases.
- Targeted analysis: no errors or warnings; informational style/deprecation notices remain. Whole-app baseline retains pre-existing warnings.
- Final testing release web build: passed.
- Deployed browser inspection: onboarding, login, signup entry, guest preview, home, agreement list and profile. The local release additionally verified actual activity details (heading, amount, description and View agreement link) and agreement details with sample records.
- Local browser verification: direct login and international signup preserve their URL and render; international signup retains email as the enabled default and shows WhatsApp as unavailable. The reviewed mobile layout is usable at 390×844.

## Remaining acceptance work

Authenticated live journeys were not exercised with another person's account. Actual OTP arrival/expiry/recovery, multi-account buyer/seller/rider updates, bank-name resolution, native camera/GPS/biometrics and provider settlement still require controlled accounts/devices and configured providers. SMS/WhatsApp/payment readiness holds were not bypassed. Existing sandbox and production configuration were not changed. Test fixtures verify recovery and gating, not external delivery or real-money settlement. This review is not a claim that every application state is defect-free.

Final Chrome check: searching United States returned its +1 entry; selecting it updated the phone-country selector. No OTP was requested. Temporary review browser and local server were closed after checks.

Update 13 November 2026: the product owner reports native camera/GPS/biometrics and real SMS/USSD delivery tested end to end on phones; see the journey review for scope.

## Dedicated journey follow-up

The broader review, actual Cognito/AppSync multi-account tests, provider-readiness results and remaining acceptance gaps are recorded separately in [JOURNEY-BY-JOURNEY-REVIEW.md](JOURNEY-BY-JOURNEY-REVIEW.md). Its evidence levels supersede the earlier unauthenticated-only scope for the specific API journeys tested there; it does not imply all native-device or provider journeys passed.

## Deployment follow-up — 13 November 2026

The reviewed application and rider-payment changes have now been deployed to testing. See [DEPLOYMENT-TESTING-2026-11-13.md](DEPLOYMENT-TESTING-2026-11-13.md) for the exact release jobs, review corrections, post-deployment checks and provider limitations. This supersedes the earlier local-only status for these published changes.
