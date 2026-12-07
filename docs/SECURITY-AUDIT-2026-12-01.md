# Security audit, 1 December 2026

Scope: the whole `cleer-app` repository (backend functions, data rules, both Flutter apps, hosting headers, CI, scripts) plus the loose files beside it. Read from the working tree. The deployed AWS settings were not inspected, and nothing was deployed.

Fixes below are in the working tree only. They reach testing on the next backend and web deploy.

## Fixed in code

### Staff and admin

| Problem | Fix | File |
| --- | --- | --- |
| A refund limit could be dodged by naming a cheap deal while deciding an expensive dispute | The amount now comes from the record the action moves | `amplify/functions/admin-action/handler.ts` |
| Approving a cancellation, lifting a release hold and waiving a fee had no money limit | All three are held to the staff member's limit | same |
| A missing limit meant unlimited | Missing now means zero, except for a super admin | same |
| A supervisor could set anyone's limit, including to "none" | Only a super admin sets a limit, and it must be a number of 0 or more | same |
| A supervisor could add a second staff account alone and use it to approve their own requests | Adding staff needs a second admin unless a super admin does it | same |
| A supervisor could suspend, remove or edit a super admin | Refused | same |
| A release hold could be lifted while a dispute or cancellation review was open | Refused until that case is decided | same |
| Freeze, unfreeze and suspend could be aimed at a staff login | Customer accounts only | same |
| A role change signed out the wrong username, leaving old access live | Correct username; the staff row is saved first so a half-finished change locks the person out | same |
| A refused attempt left no trace; a failed audit write was silent | Refusals are recorded; a failed write logs `ADMIN_AUDIT_WRITE_FAILED` | same |
| Staff could read customer data with only the emailed temporary password | Reads now need an authenticator app, as writes already did | `admin-query/handler.ts`, `shared/staff-totp.ts` |
| Password and code re-entry before money actions was off unless switched on | On by default | `shared/staff-security.ts` |
| Any staff member could edit or delete data export requests and exit surveys directly | Read only | `data/models/v6.ts`, `data/models/growth.ts` |

### Customers and signed-out visitors

| Problem | Fix | File |
| --- | --- | --- |
| Parallel guesses could exceed the 5-try cap on a deal unlock code | The try is counted before the code is compared, in one conditional write | `shared/link-otp.ts` |
| Nearby shop search (paid lookups, many reads) had no cap | 120 an hour per person or address | `public-lookup/handler.ts` |
| Every open of a deal link wrote to the deal, without limit | 12 recorded opens an hour per visitor per deal | `preview-agreement/handler.ts` |
| A trusted-person link gave unlimited upload slots; report photos were uncapped | 15 slots a day, 5 photos, bounded text | `trusted-link/handler.ts`, `backend.ts` |
| The stand-in message sender logs codes and sends nothing | Refuses to run with live money | `shared/providers/messaging-provider.ts` |
| Bank account numbers could be walked to find Cleer users | 30 checks an hour | `growth-action/v6-actions.ts` |
| Statements and the full data export went to an unconfirmed email | Confirmed email required | same |
| Two requests at once could each claim the fee-free exit offer | One fixed record per person | `account-action/handler.ts` |
| Shop promo codes could be guessed without limit | 30 tries an hour | `storefront-action/handler.ts` |
| A stage amount could be negative, zero or above the deal | Checked | `client-write/handler.ts` |
| A support thread could point staff at someone else's deal | Only a deal the customer is part of | `growth-action/handler.ts` |
| `https://cleer.ng.evil.tld` passed as a Cleer link in chat | Flagged as external | `scan-chat-message/handler.ts` |

### Highest-risk items, second pass (2 December)

| Problem | Fix | What is left |
| --- | --- | --- |
| A new account could claim another person's storage folder by sending their storage id | An id already on a profile is refused; new index on the user table | The id still comes from the app, so an id nobody has registered yet could be claimed. Reading it from the sign-in service needs an app change on every platform |
| A trusted-person link could release the money alone at any time in its 21 days | The link releases only when a rider, courier or bus booked through Cleer has moved the item. For a meet-up, a courier Cleer does not track, or no delivery, the approval goes to the owner to release with one tap. The handover code is not shown before a Cleer rider has picked up | The owner's "release the money for me" switch is still offered on deals where it now ends in a one-tap confirmation. Change the wording or hide the switch there |
| Anyone could trigger unlimited sign-up, resend and reset texts | 5 codes an hour and 10 a day per number; 200 a day for all numbers outside Nigeria; 2,000 a day in total (`OTP_ABROAD_DAILY_CAP`, `OTP_DAILY_CAP`). A rate rule on the sign-in service holds one address to 30 code requests in 5 minutes. The destination check now runs for every provider | Many addresses together can still reach the daily ceilings and stop sign-up texts for the day. A challenge before sign-up (for example Turnstile) closes that. The rate rule adds about $7 a month per environment |
| About 40 requests from one stranger used up the day's email sign-ups | One address gets 4 sends an hour and 8 a day | Five addresses can still use the 40. Raise the allowance by moving sign-up email to SES (`EMAIL_SIGNUP_DAILY_CAP`), and add the same challenge |
| File storage between customers | No code change. Testing deploys locked | Production's lock flag is set at its own deploy and was not inspected. Customers can still write under `agreements/`, because the app uploads delivery and dispute photos there; file versioning keeps the originals |

Follow-up the same day:

- The release switch on the trusted-person screen now says it works for deliveries booked in Cleer and otherwise ends in a one-tap release by the owner. The Hausa, Igbo and Yoruba lines are new and need a native reader; Pidgin shows the English.
- The three older upload screens (packaging photos, delivery photos, issue evidence) now save into the uploader's own `deliveries/` or `disputes/` folder under the deal id. The other party opens them through the server link, which checks both people belong to that deal. On a locked site the app has no access to `agreements/` at all; files already there still open through server links. Production must not turn its lock on until its installed apps carry this change.

Files: `client-write/handler.ts`, `data/models/user.ts`, `trusted-link/handler.ts`, `shared/otp-send-limits.ts`, `cognito-custom-sms/handler.ts`, `shared/email-signup.ts`, `backend.ts`.

### Many accounts, one person (4 December)

Gmail delivers `ken.nedy+2@gmail.com` and `kennedy@gmail.com` to one inbox, and every Cleer-paid reward could be collected again with a new account.

| Problem | Fix | File |
| --- | --- | --- |
| Emails were compared as typed, so Gmail dots and `+tags` made new customers | Each confirmed email and phone is claimed in canonical form (lowercase; `+tag` dropped; for Gmail, dots dropped and googlemail.com counted as gmail.com). A second live account with the same one is refused (`CONTACT_IN_USE`). A contact from a closed account may open a new one, marked `returningContact`, which gets no referral | `shared/contact-claims.ts`, `client-write/handler.ts` |
| Email sign-up accepted any address and never checked the phone | Taken addresses (in any spelling), taken phones and throwaway inboxes are refused before a code is sent; the per-address send allowance counts the canonical address | `shared/email-signup.ts`, `public-lookup/handler.ts` |
| Referral reward and welcome bonus paid to any account, compared only by user id | Both people need a confirmed phone and a verified NIN/BVN (one identity, one account), an account in good standing and different phone installs. Until then the referral waits and pays on a later deal. More than 20 paid referrals in 30 days go to staff | `log-agreement-status/handler.ts`, `shared/reward-eligibility.ts` |
| The ₦10,000 referral threshold counted the delivery fee, so two unverified accounts could qualify | Item price only | same |
| A referral code could be attached to any account at any time | Only within 7 days of sign-up and before the first completed deal | `growth-action/handler.ts` |
| Reward withdrawals checked the name typed in the app, with no identity check | Confirmed phone, verified ID, active account and the first-payout hold; the bank's own name must match the verified name | same |
| Tiny deals between one person's accounts raised the level others see | A deal counts toward a level only from ₦2,000 | `log-agreement-status/handler.ts` |

The fee-free offers (first deal free, "stay with us") were retired the same day in separate work, so they are no longer a target. Existing testing accounts get their claims from `scripts/backfill-contact-claims.ts` (prints only, unless `--execute`); duplicates become staff cases, nobody is closed. Left open: two unverified accounts of one person can still trade with each other up to the ₦10,000 limit, which now earns nothing; the device id comes from the app and is a weak signal.

Checked on testing (5 December, after the deploy): `scripts/check-contact-claims-live.py` passed. The first made-up Gmail address opened a profile; a dotted `+tag` spelling of the same address was refused with `CONTACT_IN_USE`, and the check removed everything it made. The backfill ran with `--execute`: 9 contacts claimed, 2 shared with an older account (2 staff cases opened); a dry rerun then found nothing left to claim. The case ids are now fixed per account, so running it again does not open the same case twice.

### Hosting and CI

- `customHttp.yml`: added `Permissions-Policy` (camera, microphone and location for the app itself, nothing else).
- `apps/cleer_user/web/close_payment.html`: the payment result is sent only to the app's own origin.
- `.github/workflows/ci.yml`: the workflow token is read only.

## Open: needs a decision or a deploy-side change

Ordered by risk. Items 1 to 5 were worked on in the second pass above; what is left of each is in that table.

1. **File storage between customers.** With the lock flags off, any signed-in customer can read other people's delivery and dispute files and write over files under `agreements/`. Testing deploys with `LOCK_PROOF_FILES=true`. Production follows the staged plan in `RELEASE-RUNBOOK.md`; confirm where it stands. Even locked, any customer can still write to `agreements/`. (`amplify/storage/resource.ts`)
2. **Storage folder id is taken from the app.** A new account that sends another person's storage id at first sign-in is treated as owning that person's folders. Fix: read the id from the sign-in service on the server, and add an index so it can be kept unique. (`client-write/handler.ts:63`, `shared/contact-verification.ts`)
3. **Trusted-person link can release money alone.** Whoever holds the texted link (valid 21 days) can tick the checks, reveal the handover code and approve. Needs a product decision: owner confirms release, or a shorter life. (`trusted-link/handler.ts`)
4. **Text message cost abuse.** Sign-up, resend and reset can be called by anyone, and the country and consent checks run only on the AWS sending path. Needs a challenge (for example Turnstile) before sign-up, and the checks applied to every provider. (`cognito-custom-sms/handler.ts`)
5. **Email sign-up can be switched off by a stranger.** About 40 requests use up the shared daily allowance. Needs a per-address allowance and a challenge. (`shared/email-signup.ts`)
6. **Shops and listings are readable in full without signing in**, including drafts, suspended shops and owner ids, because the public shop page reads the tables directly. Fix: serve that page through `publicLookup` and close the public read; needs a matching app change. (`data/models/storefront.ts`)
7. **Either side can freeze a paid deal** by setting it to disputed without opening a dispute, and nothing times it out. (`shared/write-guard-rules.ts:12`, `delivery-action/handler.ts:487`)
8. **A buyer can name any payout account on a deal they start**, and the seller cannot correct it after accepting, so the money sticks at release. (`shared/agreement-create.ts:52`, `shared/cancel.ts:176`)
9. **Staff acting on their own customer account.** The block only covers accounts linked by hand. Match staff email, phone and bank account automatically.
10. **Any active staff member can list every deal and read full chats**; these reads are not recorded. Supervisors can read the full audit log although the table is marked super admin only. (`admin-query/handler.ts`, `shared/admin-view-permissions.ts`)
11. **Sign-in settings.** Two-step sign-in is optional for everyone, text message is accepted for staff, passwords need 8 characters, password reset works by text, and the stolen-password check is off. (`amplify/auth/resource.ts`, `backend.ts`)
12. **Webhook addresses have no request limit**, and allow any origin although they need none. (`backend.ts:163`)
13. **On the web, sign-in tokens and a temporary password sit in browser storage** that any script on the page can read. (`packages/cleer_api/.../secure_storage_service.dart`)
14. **Function secrets.** Confirm on one testing function that secret values are not readable in its settings.
15. **Refund webhooks on the older provider format** are trusted on a fixed shared value without re-checking with the provider. (`flutterwave-webhook/handler.ts:70`)
16. **Content policy** exists only as a tag inside each page. Moving it to a response header needs the inline script in `close_payment.html` moved out first, and separate headers for the admin site.

Smaller items: sign-up reveals whether an email or phone is registered; scam check and recipient lookup return more than a payer needs; bank-name lookups have two allowances; business registry lookups have no cap; bank-check references are short; several handlers pass raw parser or provider errors to the app; shop and payment-link text fields are unbounded; `debugPrint` of error objects in six screens.

## Secrets and files

- No live credentials in the working tree. Scripts handle secrets correctly (temp files, hidden prompts, encrypted parameters), except `scripts/confirm-testing-user.sh`, which takes a password as an argument.
- One Google key for Android push is in git (`apps/cleer_user/android/app/google-services.json`, since June). Restrict it in Google Cloud to the app's package and signing certificate.
- `docs/` holds account and app ids, function names and a few email addresses. Keep the repository private.
- `cleer-revamp/backups/` (outside git) holds full copies of the tree.

## Dependencies

- JavaScript: one advisory, `zod` (memory use on very large inputs). It arrives through the Amplify build tools, which pin the 3.x line; the fix exists only in 4.6.6. Not reachable from customer input.
- `aws-cdk` is listed as a runtime package but is a build tool; move it to `devDependencies`.
- Flutter: `amplify_*` 2.12.1 to 2.16.0, `dio`, `flutter_secure_storage`, `image_picker`, `url_launcher` and others have updates inside the current version ranges (`flutter pub upgrade`). Larger jumps need testing first: `flutter_map` 8, `geolocator` 14, `go_router` 18, `sentry_flutter` 10, `local_auth` 3.
- Neither was changed here because another session was reinstalling packages in this folder.

## Checked and sound

Webhook signatures (constant-time, checked before any change); the payment proxy (fixed list of routes, no payouts or refunds reachable, secret never returned); funding and release checks; money PIN stored as a salted scrypt hash; customer passwords held by the sign-in service, never by Cleer; identity numbers stored only as keyed hashes; admin operations closed to customers; approvals bound to the exact request and single use; schema browsing off on the API; rate rule on the API; point-in-time recovery and file versioning on; no debug logging in any function.

## Verification

- `npm run typecheck:backend`: clean.
- `amplify/tests/*.test.ts`: 415 pass, 0 fail (after the second pass).
- `amplify/functions/shared/*.test.ts`: 216 pass, 0 fail.
- A local build of the backend templates succeeds; the data template is 688 KB of the 1 MB limit.
- New tests: `shared/staff-totp.test.ts`, `tests/link-otp-attempts.test.ts`, `shared/otp-send-limits.test.ts`, `tests/profile-storage-id.test.ts`, and added cases in `tests/trusted-link.test.ts` and `shared/email-signup.test.ts`. The admin action changes have no handler-level test.
- Not yet checked on a deployed site: the rate rule on the sign-in service (the operation names it matches are not listed in AWS's documentation, so it needs a live check after deploy).
