# Authentication and referral corrections — 14 November 2026

Customer testing release: Amplify hosting job 37, SUCCEED. Published JavaScript SHA-256: `defb29ee11d26fb2a102f0f533ff27edfcfd7c384b435014468ecd45914a9f1b`. Main and admin hosting branches were checked and remain unchanged. No backend, payment-provider or sender-readiness flags changed.

## Corrected behavior

- Explicit password login coordinates with Cognito Hub events, clears stale enrollment data only after successful authentication, and synchronizes the signed-in profile. Existing accounts do not enter password setup because of unrelated device signup data.
- A temporary enrollment password only requires setup when the verified signup is bound to the current Cognito user ID. An authentication state requiring password setup cannot count as fully authenticated.
- Unconfirmed-account login retains its own confirmation identifier and pending login request. Confirmation and resends no longer consult an unrelated hidden signup username; successful confirmation resumes login rather than new-account password creation.
- Email verification captures the pending email-session handle while the screen is open. Changed contact/session data produces a contact-change recovery message rather than submitting the code against a replacement session. A failed request to switch signup channels does not overwrite the active channel.
- Verification waits for session loading, prevents competing post-confirmation transitions, clears the old input after a successful resend, and explains that the latest code must be used. Async completion checks provider lifecycle.
- Signup proceeds to password setup without a compulsory identity-provider step. Identity and transaction/payout verification rules remain enforced separately. Password setup offers a sign-out exit; verification has a login fallback when there is no back stack.
- Refer and Earn has a centered content width, pull-to-refresh, an empty state, explicit rejected-referral copy, and duplicate-withdrawal prevention. Its How It Works button previously received infinite width inside a row; it now has bounded constraints. The invitation headline describes the actual qualifying reward rather than promising an unimplemented discount.

## Validation

129 customer Flutter tests passed. Added account-state tests reproduce stale-enrollment login and unconfirmed login confirmation; a session test rejects a replaced email challenge without making a confirmation request; referral layout tests cover 320px, 390px and 1200px. Static analysis found no errors or warnings in the checked authentication/referral paths (existing informational lints remain). Release web build succeeded and the hosted asset hash matches the build.

## Remaining verification

The customer's exact rejected email code was not obtained or replayed. Read-only CloudWatch inspection found no matching public-lookup error events in the inspected 24-hour window; this does not prove delivery or confirmation success. A fresh real email signup/confirmation must still be exercised by the account owner. No OTPs, account passwords or customer verification flags were modified to bypass this check. Previously supplied email has existing confirmed and abandoned unconfirmed Cognito records; those records were preserved.

Deployed browser smoke checks passed: login and international signup rendered with zero JavaScript exceptions in an isolated mobile viewport.
