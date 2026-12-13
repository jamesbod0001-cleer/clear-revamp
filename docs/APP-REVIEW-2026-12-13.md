# Whole-application review — 13 December 2026

Branch reviewed: `merge-cleer-full`, working tree as it stands (16 modified files, uncommitted). Not deployed. Nothing was changed.

## Method and limits

- Six read-only passes, one per area: customer auth and sign-up; customer agreements and payments; customer storefront, growth and support; staff admin console and shared UI; shared packages `cleer_core` and `cleer_api`; Amplify backend.
- Static reading only. Grep and file reads. No tests run, no `flutter analyze`, no live calls, no sandbox calls.
- Each pass checked its findings against [END-TO-END-REVIEW-2026-12-02.md](END-TO-END-REVIEW-2026-12-02.md) (Appendix A) and [SECURITY-AUDIT-2026-12-01.md](SECURITY-AUDIT-2026-12-01.md).
- I re-read the code for the top findings. Findings marked "checked" were confirmed in the source by me. Others are as reported by the pass and should be confirmed before fixing.
- The design system is covered separately in [DESIGN-SYSTEM-AUDIT-2026-12-13.md](DESIGN-SYSTEM-AUDIT-2026-12-13.md).

## Verdict

Not ready to take live money at scale. Eight items should be fixed before any more live payouts or staff money actions. They are in the top section below. Most other findings are product, wording or hardening work.

Several items from the 2 December report are now fixed (listed at the end). Several are still open.

## Fix first (blocks live money)

| # | Sev | Where | Problem | Status |
|---|-----|-------|---------|--------|
| 1 | High | `amplify/functions/trusted-link/handler.ts:161-164`, `evaluate-deadlines/auto-release.ts:93-97` | A trusted person's approval writes shipment `CONFIRMED` and a `BUYER_CONFIRMED` event **before** the witnessed check. Auto-release then treats that as the buyer's confirmation. A texted link can release money on a goods deal without the owner. **Checked.** | NEW |
| 2 | High | `amplify/storage/resource.ts:6, 18` | Storage is open unless `LOCK_CLIENT_ACCESS` or `LOCK_PROOF_FILES` is set to `true`. Any signed-in user can read and write `agreements/*`, and can read other people's `deliveries/` and `disputes/` files. **Checked.** | Owner accepted as is, 13 Dec 2026 (audit #1 still applies) |
| 3 | High | `amplify/functions/flutterwave-webhook/handler.ts:37-38, 73` | The v3 branch skips the HMAC and trusts a payload when the `verif-hash` header equals `FLW_V3_WEBHOOK_HASH`. A leaked value lets a caller mark refunds `SUCCESSFUL` or `FAILED`. **Checked.** | STILL OPEN (audit #15) |
| 4 | High | `amplify/functions/bank-check-webhook/handler.ts:131-134` | The raw shared secret is accepted as a signature, with no HMAC over the body. A leaked secret can forge a credit and create a payout destination for an attacker's account. **Checked.** | Owner accepted as is, 13 Dec 2026 |
| 5 | High | `amplify/functions/admin-action/handler.ts:564, 678` | `delivery.charge` (record a courier charge up to ₦500,000, applied to a seller payout or buyer refund) and `delivery.close` sit under `delivery.manage`, which support agents hold. The pass reports no second approver for either, but did not confirm the DUAL_APPROVAL list line by line. The label for the permission does not mention money. | NEW (verify dual-approval list first) |
| 6 | High | `apps/cleer_user/lib/ui/agreements/agreement_details/widgets/release_funds_bottom_sheet.dart:35-41`, `view_model/release_funds_view_model.dart:45-51` | On a milestone deal the release sheet can show "receives ₦0" while milestones load or fail, with the button enabled. The release then sends the **current** active milestone, not the one the buyer saw. The server releases whichever milestone is active, and release is irreversible. | NEW |
| 7 | High | `apps/cleer_user/lib/ui/auth/forgot_password/view_model/forgot_password_view_model.dart:155`, `amplify/auth/resource.ts` | The 24-hour payout hold after a password reset is not implemented. No Cognito trigger, no reset hook, nothing in `amplify/`. Recovery by SMS or email, so reset-then-withdraw is not held. Confidence medium: Cognito settings are outside the repo. | Owner accepted as is, 13 Dec 2026 |
| 8 | High | `packages/cleer_api/lib/src/repositories/api/flutterwave/amplify_flutterwave_repository_impl.dart:243-265`, `apps/cleer_user/lib/domain/use_cases/flutterwave/flutterwave_use_case.dart` | `createCharge` sends no idempotency key and a fresh reference each call. A timed-out tap followed by Pay again creates a second charge. `createCustomer` does send a key, so the pattern exists. | NEW |

## Money and payments (medium)

- **Transaction id is null on each attempt** (`flutterwave_use_case.dart:292-300`, `Transaction.dart:150`): retries create duplicate rows, and a charge that succeeds before a failed row write has no record. Derive the id from the provider reference so retries upsert. (Core #5)
- **Money is double naira** (`fee_calculator.dart:103`, `cleer_rules.dart:61`, `Agreement.dart:32`, `Transaction.dart:34`): rounding uses `(v*100).round()/100`. Move to integer kobo through the model and wire layer. (Core #2)
- **Two gateway-fee formulas** (`fee_calculator.dart:24-26` vs `:55-66`): the stored fee shown on statements is the unrounded one that ignores split and fee-bearer. Derive it from `PaymentBreakdown` and delete the duplicate. (Core #6)
- **Release sheet fee** (`release_funds_bottom_sheet.dart:40`): shows the stage less the bank charge but ignores the seller's fee share for recipient or split deals, so it overstates what the seller gets. Use `PaymentBreakdown.sellerReceives`. (Agreements #3)
- **Payment-link total excludes delivery** (`payment_link_checkout_screen.dart:122, 199`): the pay button shows the item total, and delivery is added later. Label it "plus delivery" or hide the total until delivery is chosen. (Agreements #4)
- **Account-limit gate checks item price only** (`agreement_review_step.dart:315`, etc.): the server checks the full amount including delivery, so a buyer near the limit passes the gate and is refused at pay. Check item plus delivery, and show the limit sheet on the server refusal too. (Agreements #7)
- **Referral withdrawal skips the new-bank hold** (`growth-action/handler.ts:220-229`): `withdrawBlock` checks only `User.firstPayoutHoldUntil`, which a saved bank does not set. Apply `newBankHoldEndsMs` to the chosen destination. (Backend #4)
- **Customer one-time service auto-pays on the seller's mark** (`client-write/handler.ts:531-535`, `auto-release.ts:78-81`): the buyer's window starts and the deal releases with no buyer action. Product decision: require buyer acknowledgement or a shorter window. (Backend #9)
- **Payout ownership check only for recipient-initiated deals** (`client-write/handler.ts:241-245`): a buyer can name any account on a sender-initiated deal. Have the seller accept the account when accepting the deal. (Backend #11)
- **Release can double-tap** (`release_funds_bottom_sheet.dart:96-99`): no busy state before the biometric prompt. Set busy on tap. (Agreements #9, low confidence on server idempotency)
- **Confirm texts omit amounts** (`disputes_page.dart:362`, `cancellations_page.dart:158`): dispute and cancel confirms do not name the naira amount or recipient; the refund flow does. (Admin #6)
- **Account-limit and new-bank wording**: the picker preselects the newest bank with no hold warning (`linked_bank_accounts_bottom_sheet.dart:36`). (Agreements #5)
- **Webhook replay**: no event-ID dedupe on Flutterwave webhooks (`flutterwave-webhook/handler.ts:88-97`). Safe today only because writes are conditional. (Backend #13)
- **Storage identity** is still taken from the app (`client-write/handler.ts:76-79`). Read it from Cognito on the server. (Backend #8)
- **Transaction update rule** (`shared/client-write-rules.ts`) allows a client to move `PENDING` to `SUCCESSFUL`, against its own comment. Not reachable today. Delete the allowance. (Backend #14)

## Identity, sign-in and privacy

- **Sentry receives email, name and phone** (`apps/cleer_user/lib/domain/use_cases/auth/auth_use_case.dart:172-180`): `sendDefaultPii=false` does not cover an explicit `setUser`. Send only the opaque user id. (Core #3, high)
- **Sign-out leaves per-phone secrets** (`amplify_auth_repository_impl.dart:216-236`): `TEMP_PASS_`, `HIDDEN_USER_`, `EMAIL_SIGNUP_`, `SIGNUP_CHANNEL_`, `VERIFIED_SIGNUP_USER_` are not cleared; sign-out is local only. (Core #7)
- **Web stores the temporary password and tokens** in browser storage (`secure_storage_service.dart:35, 77`). Still open. (Core #4, audit #13)
- **Logs carry phone numbers** (`amplify_auth_repository_impl.dart:94-156`): mask or hash the id. (Core #8)
- **Environment defaults to production** (`packages/cleer_core/lib/config/app_config.dart:3-6`): a release build missing `--dart-define=APP_ENV` talks to `main`. Fail closed. (Core #9, not verified by me)
- **Password-reset screen reveals accounts** (`forgot_password_view_model.dart:118`): "User does not exist." Answer the same for both cases. Depends on the Cognito user-existence setting. (Auth #2)
- **Customer MFA is optional** (`amplify/auth/resource.ts:24`): staff are covered by TOTP; customers are not. Require MFA, or step-up on new devices for payouts. (Backend #10)
- **Abroad sign-up** (`routes.dart:143, 160`): `read(abroadSignupProvider)!` throws after a web reload or a direct link. Redirect when null. (Auth #3)
- **Abroad ₦50 bank-check screen reachable without ID** (`router.dart:138`): gate it like `/signup/verify_id`. (Auth #4)
- **Payout list sort** (`payout_destination_screen.dart:114`): `b.createdAt!` throws on a null date. Use a null-safe comparison. (Auth #6)
- **Shop and link orders may pay a different bank** than the one labelled "Default" (`profile_screen.dart:56, 829`). Show the real default or explain which orders use which bank. (Auth #5, still open from 2 Dec)
- **Referral oracle**: `/r/` returns GENUINE, REVOKED or NOT_FOUND for any code (`public-lookup/handler.ts:186-194`). Return one neutral answer. (Storefront #9)
- **Scam shield is a phone lookup** (`shared/scam-shield.ts:60-82`): signed-out callers get masked name, "On Cleer since", completed count and restriction. Give a coarse verdict only. (Storefront #2)
- **Masked phone shows too many digits** (`preview-agreement/handler.ts:26`, `shared/link-otp.ts:41`, `growth-action/handler.ts:468`): `+234801 ••• 5678` shows 10 of 13 digits. Use one helper that shows `+234` and the last two. (Storefront #1)
- **Staff invite reveals whether a number has an account** (`shared/store-staff.ts:65-72`); INVITED staff never expire. Return the same response and add an expiry. (Storefront #3)
- **An agreement link can send SMS to any invited person** (`shared/link-otp.ts:24-38`): add a per-number daily cap across links, plus a captcha. (Storefront #4)
- **Rider link never expires** (`shared/rider-link.ts:17-25`): each use extends by 7 days. Add an absolute cap of 30 days. (Storefront #8)
- **Preview view for link holders** (`preview-agreement/handler.ts:60, 118-141`): when unlocked, the bank name, account name and last four go to anyone with the link. Confirm this is intended. (Storefront #7)
- **Stadia tiles load without a key** (`apps/cleer_user/lib/ui/delivery/widgets/live_delivery_map.dart:49-50`, `meetup_pin_map.dart:23-24`): a build without `MAP_TILE_URL`, including mobile, requests Stadia with no key. Default to OpenStreetMap in code. (Storefront #5)
- **A Google API key sits in `google-services.json`** (`apps/cleer_user/android/app/google-services.json:18`): confirm the console restriction. Low confidence. (Storefront #14)
- **Ava / support copy**: "Online · human agent" shows while a request is only queued (`support_chat_screen.dart:83`, still open). Use "Request sent · a person will reply".

## Staff console (admin)

- **Support can remove scam-shield reports** (`support_page.dart:617`, `handler.ts:864`): one confirm, no reason, no second person. Require a reason and a second admin for removal. (Admin #2)
- **Team page money controls** (`team_page.dart:225, 310-312`): refund-limit chips and Approve buttons show to supervisors, whom the server refuses. Enable chips for super admins only, and show Approve only when the viewer holds the request's permission. (Admin #3)
- **Expired approvals still show Approve** (`team_page.dart:310`, still open from 2 Dec): hide it and show "Expired". (Admin #4)
- **Every role can browse every deal** (`admin_router.dart:42`, `admin-view-permissions.ts:5`): transactions and deal detail have no read permission, and reads are not logged. Give them a permission and log reads. (Admin #5, Backend #7, still open from audit #10)
- **Overview revenue shown to all staff** (`overview_page.dart:80-86`): show revenue tiles only to roles with `refund.issue` or `team.manage`. (Admin #10)
- **Staff ID flow cannot be completed** (`team_page.dart`, `customer_support_panel.dart`): the field asks for a staff ID the Team page never shows. Show a copyable ID on the Team card. (Admin #7)
- **Raw codes on staff screens** (`customer_support_panel.dart:261, 150`, `team_page.dart:80, 355`, `disputes_page.dart:453`, `access_security_page.dart:266`): breaks the owner's plain-words standard. (Admin #7)
- **Pages outside the kit**: `customer_support_panel.dart` (the busiest support surface), `overview_page.dart`, `change_name_dialog.dart`. (Admin #9, see design audit)
- **Unguarded date parsing and raw errors** (`common.dart:11, 51`, `shell.dart:32`): an empty or non-ISO date blanks the page; raw Dart errors reach staff. Use `DateTime.tryParse` and a plain message. (Admin #8)
- **Staff MFA**: TOTP is enforced server-side (checked by the pass). Customer MFA is the gap, above.

## Trust, delivery and storefront

- **Stale prototype folder** (`apps/cleer_user/lib/ui/storefront/proto/`): made-up "Tunde's Gadgets" data, still in the tree and imported only by itself. Delete. (Storefront #10, still open)
- **"Watch video" fails silently** (`public_storefront_screen.dart:434-437`): show a message. (Storefront #11)
- **Supplier tile opens Send funds** (`business_tools_screen.dart`, `_openRealTool`): rename the tile or build the supplier flow. (Storefront #13)

## Shared packages and hygiene (low)

- **Dead code**: `FLW_ACCESS_TOKEN` save/get/clear (`secure_storage_service.dart:34, 66`); `FeeCalculator.calculateChargeAmount` and `calculateTotalFee`; `CleerRules.walletEnabled`; `Transaction.totalPaid` (double-counts the fee); `performVoidOperation`; a commented-out 37-line resolver in `payout_destination_view_model.dart:137-173`. Delete them. (Core #11, #12; Auth #9)
- **Agreement preview falls back to the guest key** on a token-refresh failure (`amplify_agreement_service_client.dart:394`): a signed-in user is silently downgraded. Use the guest key only for a real guest. (Core #10)
- **Pre-registered payout account**: a payout destination can be created by key before its owner's bank check, causing `ACCOUNT_IN_USE` (`payout-destination.ts:24`). Low confidence. (Backend #15)
- **Localisation gap**: `SMS_CONSENT_REQUIRED` is hard-coded English (`error_messages.dart:55`). (Auth #8)
- **Jargon on the device screen**: "remembered sign-in status", "sessions" (`app_en.arb:3649, 3654`, still open). (Auth #7)

## Fixed since the 2 December report (do not re-report)

- Paused account resumes after sign-in (`auth_use_case.dart:300`).
- Saved payout account can be removed (remove sheet and provider exist).
- "Needs action" copy branches by role and status.
- Account and security reachable from the profile.
- "This isn't me" moves to the blocked step.
- Exit survey has a confirm dialog.
- Milestone silence is 72 hours; deadline job no longer releases on dates.
- Chargebacks are handled (`flutterwave-webhook/handler.ts:76-79, 208-218`).
- Foreign card 4.8% is sent as `expectedTotal` and checked on the server.
- Bank transfer and USSD charge the buyer's total.
- Staff permission chips show state; phone masking and payout destination fixes (#157, #160, #163, #165, #154).
- Agreement create sends a client request id (partly addresses audit 186; server dedupe not verified here).

## Decisions for the owner

Items 2, 4 and 7 of the fix-first table were accepted as they are (owner, 13 December 2026). They stay open in the code.

1. **New-bank hold: 24 hours or 1 hour?** The code in this tree says 24 hours (`shared/rules.ts:14`, `cleer_rules.dart:40`). The owner's note says 1 hour for the 13 December change (PR #94). Confirm which is intended, and whether PR #94 is on this branch. The cutoff date (7 December 2026) is also in the code and should be stated on the Fees page.
2. **Password-reset hold**: should a reset delay payouts for 24 hours? If yes, it needs a Cognito trigger (finding 7).
3. **One-time service auto-pay**: keep the seller's mark as the release trigger, or require buyer acknowledgement?
4. **Customer MFA**: required, or step-up only for payouts?
5. **Trusted-person release**: should a texted link ever release money without the owner, even when witnessed?
6. **Staff access to deals**: which roles may browse every deal and see buyer and seller names?
7. **Delivery charges**: should recording a courier charge need a second approver above a set amount?
8. **Scam shield**: is a signed-out phone lookup acceptable at all?
9. **Preview view**: should a link holder see bank details before accepting?

## Suggested order

1. Items 1 to 8 in the top table (trusted link, storage, webhooks, admin charge, release milestone, reset hold, charge idempotency).
2. The money items: transaction id, kobo, fee formulas, release sheet fee, payment-link total.
3. Privacy: Sentry scope, sign-out secrets, logs, phone masking, scam shield, staff invite oracle, SMS cap.
4. Staff: remove scam reports, team money controls, expired approvals, deal browsing, overview revenue.
5. Wording, dead code and the stale prototype folder.

Each fix should be checked on testing before live (for testing only; no production). The release sheet and trusted-link changes need a walk-through on the testing site.
