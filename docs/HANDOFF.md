# Cleer revamp — gap fixes (Flutter + Amplify)

Built against `jamesbod0001-cleer/clear-revamp@main`. Paths mirror the repo, so copy `handoff/flutter/*` over the repo root.
Reference design: `Cleer Prototype.dc.html` (every gap has a "Show me" button).

Legend: **R** = replaces an existing file · **N** = new file · **S** = paste a snippet into an existing file.

| # | Gap | Files |
|---|---|---|
| 01 | Cancelled / rejected agreements showed "Unknown" | R `ui/agreements/extensions/agreement_ui_extensions.dart` |
| 02 | Activity unreachable on mobile | N `domain/providers/activity/unread_activity_provider.dart`, N `ui/home/home/widgets/activity_bell_button.dart`, S home_screen |
| 03 | Auto-release deadline invisible | N `agreement_details/widgets/auto_release_countdown.dart`, R `confirm_item_received_card.dart` |
| 04 | Fees unexplained | N `create_agreement/widgets/fee_breakdown_card.dart`, S agreement_review_step |
| 05 | Milestone progress hidden | N `agreements/widgets/agreement_milestone_progress.dart`, S agreement_card |
| 06 | "Awaiting response" dead end | N `agreement_details/widgets/awaiting_response_card.dart`, S agreement_details_screen, backend |
| 07 | Trust score unexplained | R `packages/cleer_ui/lib/widgets/trust_score_badge.dart`, N `home/widgets/trust_score_explainer_sheet.dart` |
| 08 | No search / sending-receiving filters | R `agreements_state.dart`, R `agreements_view_model.dart`, N `agreement_search_field.dart`, S ongoing view |
| 09 | Weak Home hierarchy | R `home/widgets/escrow_summary_card.dart`, S home_screen |
| 10 | No payout preview / rating after release | R `release_funds_bottom_sheet.dart`, N `rate_counterparty_sheet.dart`, N `amplify/data/models/rating.ts` |

Note on 08: the existing code already has `needsAction` / `awaitingOtherParty` filters. This change adds `sending`, `receiving` and search on top of them.

## After copying

1. Merge `lib/ui/core/localization/arb/app_en.additions.arb` into `app_en.arb` (and other locales), then run `flutter gen-l10n`.
2. Run `dart run build_runner build -d` (freezed state + riverpod generators changed).
3. In `agreement_ui_extensions.dart`, keep your existing `DisputeReasonUIExtension` block at the bottom (it's unchanged and was left out for brevity).
4. ~~Dimens tokens check~~ fixed in v2: `escrow_summary_card.dart` now uses literal values only.

## Snippets

**home_screen.dart: app bar + summary card (02, 07, 09)**
```dart
// actions: in the mobile header row
const ActivityBellButton(),

EscrowSummaryCard(
  // ...existing args
  onNeedsActionTap: () {
    ref.read(agreementsViewModelProvider.notifier).openWithFilter(OngoingAgreementFilter.needsAction);
    AgreementsRoute().go(context);
  },
  onAwaitingTap: () {
    ref.read(agreementsViewModelProvider.notifier).openWithFilter(OngoingAgreementFilter.awaitingOtherParty);
    AgreementsRoute().go(context);
  },
  onTrustScoreTap: () => TrustScoreExplainerSheet.show(context,
    factors: TrustScoreFactors(score: trustScore, completedAgreements: stats.successful,
      onTimeReleaseRate: stats.onTimeRate, disputesLost: stats.disputesLost,
      isPhoneVerified: true, isEmailVerified: user.isEmailVerified ?? false),
    onVerifyEmail: () => AddEmailRoute().push(context)),
),
```

**agreement_card.dart (05)**: under `agreement.getActionWidget(...)`:
```dart
if (agreement.disbursementType == DisbursementType.milestones) ...[
  Gap(Dimens.spacing.sp8),
  AgreementMilestoneProgress(agreement: agreement),
],
```

**ongoing_agreements_view.dart (08)**: above `_OngoingFiltersRow`:
```dart
if (ongoingAgreementsState.value?.isNotEmpty == true) ...[
  Padding(padding: EdgeInsets.only(top: Dimens.padding.p16), child: const AgreementSearchField()),
  const _OngoingFiltersRow(),
],
```
In `getFilterText()` add:
```dart
OngoingAgreementFilter.sending => l10n.sending,
OngoingAgreementFilter.receiving => l10n.receiving,
```
For "filtered result is empty", replace `SizedBox.shrink()` with an `AppEmptyState` that names the query.

**agreement_review_step.dart (04)**: replace the current total/fee rows with:
```dart
FeeBreakdownCard(
  amount: state.amount,
  counterpartyName: state.recipientName,
  isRequest: type == AgreementType.request,
  bearer: state.feeBearer,              // add to CreateAgreementState, default FeeBearer.sender
  onBearerChanged: viewModel.setFeeBearer,
),
```

**agreement_details_screen.dart (06)**: where pending + initiator:
```dart
if (agreement.isAwaitingResponseFor(user))
  AwaitingResponseCard(
    agreement: agreement,
    counterpartyName: agreement.counterparty(user)?.firstName ?? l10n.theOtherParty,
    onSendReminder: () => ref.read(agreementUseCaseProvider).sendReminder(agreement.id!),
  ),
```

## Backend changes needed

- **Reminders (06):** add a `sendAgreementReminder(agreementId)` custom mutation. It reuses `dispatch-activity-notification` to push and SMS the counterparty, and is rate-limited to once every 12h per agreement (store `lastReminderAt` on Agreement).
- **Fee bearer (04):** add `feeBearer: a.enum(['SENDER','SPLIT','RECIPIENT'])` to Agreement. Apply it in `flutterwave-proxy` (charge amount) and `process-payouts` (payout amount). Until that ships, hide the selector by passing `onBearerChanged: null`.
- **Ratings (10):** register `models/rating.ts` in `data/resource.ts`. Fold the average stars into the trust score calculation.
- **Mark activities read (02):** add `markActivitiesRead(userId)` to the activity repository. Call it from `ActivityTimelineScreen` on open, so the bell badge clears.


---

# v2 — sign-up/login, Home, guest preview, Profile, referrals, payment links, support chat

## Fixes to v1
- **escrow_summary_card.dart:** rebuilt to match the polished Home (stat columns, trust pill, escrow footer). It uses no Dimens tokens that might not exist. New args: `isNewAccount`, `onNeedsActionTap`, `onAwaitingTap`, `onTrustScoreTap`.
- **confirm_item_received_card.dart:** "Report issue" now uses the existing `ReportIssueRoute(id:, $extra:).push` instead of an assumed sheet helper.
- **release_funds_bottom_sheet.dart:** no longer assumes `releaseFunds()` returns a bool. It awaits the call, reads the view model's AsyncValue through `ProviderScope.containerOf`, and only opens the rating sheet if there's no error.

## New / replaced files
| Area | Files |
|---|---|
| Sign-up (11, 15) | R `auth/create_account/widgets/create_account_form.dart`: phone step → name step (+ optional email). Same view model and `signUp()`. |
| Code screen (12) | N `auth/verify_phone_number/widgets/otp_help_row.dart`: replaces ResendCodeTimer (countdown → Resend SMS / WhatsApp). |
| Password (13) | R `auth/create_password/widgets/password_validation_checklist.dart`: neutral → green checks, strength meter. |
| Biometrics (16) | N `domain/services/biometric_service.dart`, N `auth/widgets/biometric_unlock_tile.dart`, N `auth/quick_unlock/widgets/quick_unlock_screen.dart` |
| Login (16) | R `auth/login/widgets/login_form.dart`: one auto-detecting field, inline error, biometric button |
| Welcome (14, 15) | R `auth/registration_success/widgets/registration_success_screen.dart`, N `home/home/widgets/setup_checklist_card.dart` |
| Guest preview | N `domain/providers/guest/guest_mode_provider.dart`, N `ui/preview/preview_intro_screen.dart`, N `ui/preview/guest_gate.dart` (`guestGuard()` + `GuestBanner`) |
| Home | R `home/home/widgets/quick_actions_section.dart`: white action cards + Payment link / Refer & earn tiles |
| Profile | N `profile/profile/widgets/profile_identity_card.dart` (trust ring + badges), N `profile_settings_group.dart` |
| Referrals | N `domain/providers/referral/referral_provider.dart`, N `ui/referrals/widgets/referrals_screen.dart`, N `amplify/data/models/referral.ts` |
| Payment links | N `domain/providers/payment_link/payment_link_provider.dart`, N `ui/payment_links/widgets/{payment_links_screen, create_payment_link_sheet, payment_link_detail_screen}.dart`, N `ui/payment_links/checkout/payment_link_checkout_screen.dart`, N `amplify/data/models/payment-link.ts` |
| Support + AI | N `ui/support/view_model/support_chat_view_model.dart`, N `ui/support/widgets/support_chat_screen.dart`, N `amplify/data/models/support.ts`, N `amplify/functions/support-ai-agent/{resource,handler}.ts` |

Strings in the v2 screens are inline so you can review the copy. Move them to `app_en.arb` before merging.

## pubspec additions (apps/cleer_user)
```yaml
local_auth: ^2.3.0
flutter_secure_storage: ^9.2.2
share_plus: ^10.0.0
qr_flutter: ^4.1.0
```
- **iOS:** add `NSFaceIDUsageDescription`.
- **Android:** add the `USE_BIOMETRIC` permission, and make `MainActivity` extend `FlutterFragmentActivity`.

## routes.dart additions
```dart
@TypedGoRoute<PreviewRoute>(path: '/preview')                       // public
@TypedGoRoute<QuickUnlockRoute>(path: '/unlock')                    // public, redirectTo
@TypedGoRoute<PaymentLinkCheckoutRoute>(path: '/p/:handle/:slug')   // public, like /a/:shortCode
// under ProfileRoute:
TypedGoRoute<ReferralsRoute>(path: 'referrals'),
TypedGoRoute<PaymentLinksRoute>(path: 'payment_links', routes: [
  TypedGoRoute<PaymentLinkDetailRoute>(path: ':id'),               // $extra: PaymentLink
]),
// HelpSupportRoute → build SupportChatScreen
```

## router.dart redirect changes
- Allow the shell routes when `ref.read(guestModeProvider)` is true, even when signed out.
- Signed in + `biometricEnabled` + `!sessionUnlocked` → `QuickUnlockRoute(redirectTo: location)`.
- Onboarding: after the last slide, and on "Skip", go to `PreviewRoute`.

## Wiring
- **AppNavigationShell (mobile):** put `const GuestBanner()` in a `Column` above the `NavigationBar`.
- **Guest guard:** wrap money-moving actions in `guestGuard(context, ref, () => …)`. That covers send, request, release, report, pay, decline, reminders, withdraw, create link, and share.
- **Sample data:** domain providers return sample data when `guestModeProvider` is true (agreements, activities, profile, payout destinations).
- **Verify screen:** swap `ResendCodeTimer` for `OtpHelpRow`. Add `autofillHints: [AutofillHints.oneTimeCode]` to the pinput and an "Edit number" `TextButton` (pop) under the subtitle.
- **Create password screen:** add `const BiometricUnlockTile()` under the checklist.
- **Create account screen:** pass `onStepChanged` to update `StepProgressIndicator`.
- **Home:** for new users (0 agreements, account < 7 days old), show `SetupChecklistCard` instead of Recent activity, plus an empty "No activity yet" state.
- **Profile screen:** replace the header with `ProfileIdentityCard`. Below it go `UserPerformanceStatsCard` (existing), a verify-email nudge, a payout-account tile, and `ProfileSettingsGroup`s: *Grow with Cleer* (Refer & earn, Payment links), *Security* (BiometricUnlockTile as trailing, change password, devices), *Preferences*, *Support* (Help → SupportChatScreen).

## Backend
- **Register models:** `Referral`, `PaymentLink`, `SupportThread` and `SupportMessage` in `data/resource.ts`. Add `referralCode`, `referredByCode` and `referralBalance` to User. Create the `ADMIN` Cognito group.
- **Referrals:** set the code on post-confirmation. Qualify inside `log-agreement-status` when the referee's first agreement of ≥ ₦10,000 is RELEASED. Pay out through `process-payouts` with a REFERRAL type. Block self-referrals by device, bank and BVN.
- **Payment links:**
  - Add a `createPaymentLink` mutation (server-generated slug).
  - Add `createAgreementFromLink(linkId, amount)`, which creates an AWAITING_FUNDING agreement with the buyer as sender.
  - Serve the public page from the Flutter web build at `/p/:handle/:slug`. `button.js` only opens that URL.
  - Increment `views` and `paidCount`.
- **Support AI:**
  - AVA needs no key: enable the model in Bedrock model access (see `docs/RELEASE-RUNBOOK.md`).
  - Add an `askSupportAgent` custom mutation pointing to `support-ai-agent`.
  - The agent is read-only: it never moves money. It escalates by setting the thread to `WAITING_HUMAN` and notifying admins. Admins reply by creating `SupportMessage(sender: ADMIN)`, which reaches the app over a subscription.
  - Needs an admin console (web) or Slack bridge, which isn't in this package.
- **WhatsApp code:** optional. Use a WhatsApp Business OTP template (e.g. via Termii) behind a `resendCodeViaWhatsApp` mutation, or omit `onSendWhatsApp`.


---

# v3: link security (agreement and payment links)

## Problems found in the current code
1. **Guessable codes.** `ShortCodeGenerator` makes `ABC-234` codes: 3 letters + 3 digits, about 7M combinations, using a non-secure `Random`. A script can try them all.
2. **Public data leak.** `preview-agreement` returns full names, the exact amount, the description, and the **recipient's bank name and full account number** to anyone holding the code.
3. **Link hijacking.** In `join-agreement`, the first signed-in user who has the code becomes the counterparty. A forwarded or screenshotted link can be taken over.
4. **Slow lookups.** Both functions `list` with a filter (a table scan) instead of the existing `shortCode` index.

## Fixes in this package
- **R** `packages/cleer_core/lib/utils/short_code_generator.dart`: 12 characters with `Random.secure()`, formatted `XXXX-XXXX-XXXX`. Better still, move generation to the server.
- **R** `amplify/functions/preview-agreement/handler.ts`:
  - Minimal preview for non-invitees: first name plus last initial, category, an amount range and the masked locked-to number.
  - Bank account is never shown in full, only the last 4 digits.
  - "Not found" and "unavailable" return the same error, so codes can't be probed.
  - Every open is logged.
- **R** `amplify/functions/join-agreement/handler.ts`: the caller's Cognito-verified `phone_number` must equal `invitedPhone`. It also enforces revoked, expired and single-use links, uses an optimistic-concurrency condition, and logs every attempt.
  - **Keep** your existing payout-destination and milestone code.
- **N** `amplify/data/models/agreement.link-security.ts`: new Agreement fields (`invitedPhone`, `linkLocked`, `linkSingleUse`, `linkExpiresAt`, `linkRevokedAt`, `linkOpenCount`), the `LinkEvent` model, and specs for `revokeAgreementLink`, `regenerateAgreementLink` and `verifyCleerLink`.
- **N** `ui/agreements/accept_agreement/widgets/link_locked_view.dart`: maps the error codes to clear screens ("for someone else", "expired", "already used"), with a Report button.
- **N** `ui/security/verify_link/verify_link_screen.dart`: paste-and-check, with an instant local look-alike-domain check before calling the server.
- **N** `ui/agreements/agreement_details/widgets/link_security_sheet.dart`: lock, single-use, hidden details, an activity log and revoke / regenerate.

## Also do
- **Number on create:** `createAgreement` must store the counterparty number entered on the review step as `invitedPhone` (E.164).
- **Rate limiting:** add an AWS WAF rate-based rule on the AppSync API, e.g. 100 requests / 5 min / IP for `getAgreementPreview` and `verifyCleerLink`.
- **Universal / App Links:** `apple-app-site-association` and `assetlinks.json` already exist. Add the `/p/*` and `/t/*` paths so real links open the app.
- **Payment links:** sign `handle`, `slug` and `amount` on the server. `createAgreementFromLink` must load the amount from the database, never from the client.
- **In-app warnings:** chat warns both people when a message contains an account number or "pay me directly".
- **Routes:** add `VerifyLinkRoute` (/verify_link, public). Home's "Got an agreement link? → Paste" should open it.


---

# v4: growth and retention

## New files
| Feature | Files |
|---|---|
| Cleer Wallet | `domain/providers/wallet/wallet_provider.dart`, `ui/wallet/widgets/wallet_screen.dart` |
| Levels | `ui/levels/widgets/levels_screen.dart` (level specs + screen) |
| Seller badge | `ui/badge/widgets/seller_badge_screen.dart` (story rendered to a 1080×1920 PNG and shared) |
| First-free + win-back | `domain/providers/promo/promo_provider.dart`, `ui/home/home/widgets/promo_cards.dart` |
| Exit survey | `ui/profile/close_account/exit_survey_sheet.dart` |
| Backend | `amplify/data/models/growth.ts`: WalletLedger, Promo, ExitSurvey, plus User fields and functions |

## Wiring
- **Routes** under ProfileRoute: `wallet`, `levels`, `badge`.
- **Home:** `PromoCard` under the hero, plus Wallet and Level tiles for returning users.
- **Payment-method sheet:** add Cleer Wallet as the first option ("FASTEST"), calling `wallet.payAgreement(id)`.
- **Review step:** if `activePromoProvider` covers the amount, show "fees covered by Cleer" and send `promoId` to `createAgreement`.
- **Profile:** add rows for Cleer Levels, Cleer Wallet, Seller badge and Close account (opens `ExitSurveySheet`).
- **Storefront:** a "Badge" button next to Share.
- **pubspec:** add `path_provider`. A WhatsApp sticker export needs a sticker plugin, or ship a static sticker pack.

## Backend tasks
- **Wallet:** ledger-only balances with idempotent references. `release-funds` sends money to the wallet when the user has opted in.
  - **Check licensing:** confirm the CBN licence needed to hold balances, or use a licensed partner wallet.
- **Levels:** recompute in `log-agreement-status`. Perks are enforced in `evaluate-deadlines` (release window), cashback ledger rows and support priority.
- **Promos:**
  - Create FIRST_FREE when a user signs up.
  - A daily `detect-dormant` job creates WINBACK at 30, 45 and 60 days and sends push + SMS, with at most 3 nudges.
  - The server re-validates the promo and sets `feeWaived`.
- **Exit:** log every answer. Pausing an account keeps the user's data. Closing is blocked while any agreement is open or the wallet balance is above zero.


## v4.1: Wallet set to "Coming soon" (no licence yet)
- `kWalletEnabled = false`. WalletRoute builds `WalletComingSoonScreen`, which has a "Notify me" button.
- Home tile and Profile row read "Coming soon". The wallet is **not** shown as a payment method.
- `release-funds` always pays out to the bank. Don't deploy the `WalletLedger` model or the wallet mutations yet.


---

# v5: production build (complete)

**I couldn't compile or run any of this.** Before merging:
1. Copy `handoff/flutter/*` over the repo root.
2. Run `flutter pub get`, `dart run build_runner build -d` and `flutter analyze` in apps/cleer_user, apps/cleer_admin and packages/*.
3. Run `npx ampx sandbox`, then `npx ampx generate graphql-client-code` / `flutter generate` for the models.
4. Work through the click map below.

## What changed since the first v5 drop
- **Split decisions work end to end.** `process-payouts` pays the seller pct% and refunds the remainder to the buyer's charge.
  - It's idempotent (`splitRefundDone` plus existing Refund rows).
  - Pct is clamped between 10 and 90.
  - It handles both card charges and virtual-account charges (resolves `van_` IDs).
- **Payout safety.**
  - Every payout must go to an account whose name matches the seller's verified legal or business name (score ≥ 0.85).
  - After 3 failures, or on a name mismatch, the payout is held (`payoutHold`). An exception case is raised and the seller is notified.
  - Finance can use **Retry payout** or **Change payout account** in the console.
- **Refund bug fixed.** `process-refund` now refunds whenever a funded agreement is cancelled or rejected and a successful buyer charge exists. Before, request agreements (seller-created) were skipped.
- **Full replacements** (no snippets left):
  - `join-agreement`: v3 link security plus the original payout and milestone linking plus the account limit.
  - `evaluate-deadlines`: hourly auto-release, overdue dispute responses moved to review, and tracked deliveries no longer advance by date.
  - `log-agreement-status`: completedCount, trust score, level, referral qualification, listing soldCount.
  - `flutterwave-proxy`: funding guard.
- **The funding guard reads `meta.cleer_agreement_id`**, which the app already sends on charges and virtual accounts, so there's no client change. The proxy service client now strips the `CODE|` prefix so error text is clean.
- **Promos are applied server-side.** On create, `track-account-volume` validates the buyer's promo (or the soonest-expiring valid one), waives the fee once and decrements `usesLeft`.
- **New functions:**
  - `growth-action`:
    - Onboarding: FIRST_FREE promo and referral attribution.
    - Referrals: summary, and real withdrawal to the user's own bank.
    - Payment links: create, list, toggle, and create an agreement from a link.
    - Active promo, wallet waitlist, ratings, reminders, mark activity read.
    - Link status, revoke and regenerate.
    - Support thread, send and escalate.
  - `public-lookup` (API key): the public payment-link page with a seller card (and a view counter), plus **Verify a link** with look-alike domain detection.
  - `account-action` (exit survey): claim offer, pause, close. Close is blocked while any agreement is open, then disables the Cognito user.
- **The support AI agent is fully wired.** It loads thread history, lists the user's real open agreements as a tool, saves every reply, and hands off by setting `WAITING_HUMAN`. Admins reply from the Support page.
- **Real vendor adapters** (selected by env var; mocks are refused in prod):
  - `shared/providers/dojah.ts`: NIN + selfie, CAC basic + advance (directors).
  - `shared/providers/shipbubble.ts`: aggregator covering GIG, Kwik and others. Address validation, rates, label booking, cancel, and HMAC-SHA512 webhooks.
  - `shared/providers/africastalking.ts`: SMS, USSD and voice IVR (`GetDigits`). Riders press 1–4 on a call.
  - The generic HTTP adapters are still there if you pick another vendor later.
- **Admin console:**
  - **Invite** (Cognito `AdminCreateUser`, email invite, username `staff-<uuid>`).
  - **My requests → Run** for approved four-eyes actions (one use each).
  - Retry payout and change payout account.
  - Cognito calls resolve usernames by `sub` (`ListUsers`). Before, they wrongly used the sub as the username.
- **Existing screens wired** (full replacement files, ready to copy):
  - `agreement_details_screen.dart`: Delivery, Chat and Problem/Dispute buttons; Send reminder (awaiting response); Link security sheet.
  - `agreement_review_step.dart` and `agreement_details_step.dart` (accept): limit gate before create and accept.
  - `home_screen.dart`: account limit card.
  - `profile_screen.dart`:
    - Verification section (NIN, CAC).
    - Grow section (storefront, payment links, referrals, levels, badge, wallet).
    - Verify a link; pause or close the account.
    - The Play Store link now opens the real listing (it used to do nothing).
  - `activity_timeline_screen.dart`: marks activities read on open.
  - `registration_success_screen.dart`: runs onboarding and shows the real sender's name on the invite card.
  - `main.dart`: warms the biometric flag.
  - `routes.dart` / `router.dart`: ReportIssueRoute now opens the dispute flow; `/r/:code` referral links; wallet "Notify me".
  - `cleer_core.dart` / `cleer_api.dart`: exports.
- **Every v2–v4 TODO is filled in:**
  - Referral, payment-link, promo and wallet providers.
  - Support chat, including photo attachments.
  - Verify-link, rating and checkout (seller card, then create agreement, then pay).
  - Referral withdrawal.
  - WhatsApp sticker: a 512×512 PNG through the share sheet. No plugin needed; users add it with WhatsApp's sticker maker.
- **Platform:**
  - `Info.plist`: camera, photos, location, Face ID and microphone usage strings.
  - `AndroidManifest.xml`: permissions, plus app links for `/s/`, `/p/`, `/r/` and `/verify_link`.
  - AASA paths.
  - `MainActivity` extends `FlutterFragmentActivity`.
  - pubspec additions.

## Account limits (lifetime, per account)
| Tier | Requirement | Limit |
|---|---|---|
| PHONE | Phone verified at sign-up | ₦50,000 total |
| NIN | NIN + selfie (name locked) | ₦1,000,000 total |
| BUSINESS | CAC (BN or RC), approved by admin | ₦20,000,000 total |

Enforced in the app (create, accept, buy, checkout) and on the server: the create guard, join-agreement and flutterwave-proxy.

## One-time setup (needs your accounts; can't be done from code)
- **Secrets** (`npx ampx sandbox secret set`, and in branch settings for prod):
  - `NIN_PEPPER`, `IDENTITY_API_KEY`, `IDENTITY_APP_ID`
  - `SHIPBUBBLE_API_KEY`
  - `MESSAGING_API_KEY`, `MESSAGING_INBOUND_SECRET`
  - `COURIER_MOCK_SECRET`
  - the existing FLW_*
- **Env (prod):**
  - Identity: `IDENTITY_PROVIDER=dojah`, `IDENTITY_BASE_URL=https://api.dojah.io`
  - Courier: `COURIER_PROVIDERS=shipbubble`, `SHIPBUBBLE_CATEGORY_ID=<id>`
  - Messaging: `MESSAGING_PROVIDER=africastalking`, `MESSAGING_USERNAME`, `MESSAGING_SENDER_ID`, `MESSAGING_VOICE_NUMBER`
  - USSD: `USSD_CODE`
  - Support: `CLEER_SUPPORT_PHONE`
- **Vendor dashboards:**
  - Shipbubble webhook → `<courierWebhookUrl>?provider=shipbubble`.
  - Africa's Talking USSD, SMS and voice callbacks → `<riderGatewayUrl>?secret=<MESSAGING_INBOUND_SECRET>`.
  - Both URLs are printed in `amplify_outputs.json → custom`.
- **Check in each vendor's sandbox** (field names come from their public docs, which I couldn't test against):
  - Dojah's NIN-selfie path (`/api/v1/kyc/nin/verify`) and the selfie confidence field.
  - Shipbubble's `category_id`.
  - Africa's Talking voice `direction` / `destinationNumber`.
  - Dojah checks liveness before NIN or BVN using `/api/v1/ml/liveness` by default.
  - For Dojah sandbox, set `IDENTITY_PROVIDER=dojah`, `DOJAH_BASE_URL=https://sandbox.dojah.io`, your sandbox `DOJAH_APP_ID`, and `DOJAH_SECRET_ID` to the testing secret's ARN or name in AWS Secrets Manager. Store the raw key or a JSON object with `DOJAH_SECRET_KEY` inside that secret.
  - Use the testing backend with sandbox business mode. In the app, submit NIN `70123456789` with a clear selfie and account names matching the sandbox's identity record. The sandbox bank check query `lookupDojahSandboxBank` accepts account `3046507407` and bank code `011` from a verified test account.
  - Run the mocked failure and replay tests with `TSX_TSCONFIG_PATH=amplify/tests/tsconfig.json node --import tsx --test amplify/tests/dojah-sandbox.test.ts`.
- **First super admin:**
  - Create one Cognito user by hand.
  - Add them to the `ADMIN` and `SUPER_ADMIN` groups.
  - Create a `StaffMember` row (id = sub).
  - Everyone else is invited from Team.
- **WAF** rate rule on AppSync for `getAgreementPreview` and `publicLookup` (100 requests / 5 min / IP).
- **Cleer Wallet stays off** (`kWalletEnabled=false`) until a CBN-licensed partner wallet is chosen. The screen collects a waitlist, and money actions are refused by design.

## Decided: packing video before bus shipment
**Best practice, not required.**
- *Required:* waybill number, waybill photo, at least one sealed-package photo.
- *Recommended:* packing video. It's marked RECOMMENDED in the app; admin shows "No packing video" on bus deliveries.

## Click map (test every row)
**Onboarding**
- Skip → /preview → shell in guest mode. Money actions show the sign-up sheet.
- cleerpayments.com/r/CODE → sign-up → welcome screen (referral attributed, first transaction free).

**Home**
- Limit card → Verify ID or Business.
- Bell → activity (badge clears).
- "Got a link?" → /verify_link.

**Verify ID**
- NIN → selfie → Verified / Review / Failed.
- Failed → Try again (back to NIN or selfie, depending on the reason) or Contact support.

**Business (CAC)**
- Type → Number → Find → Role + certificate → Submit → Under review.
- Approved → View my storefront.

**Limit gate**
- Over the limit on create, accept, buy or checkout → sheet → Verify NIN / Verify business. "Not now" closes it.

**Agreement details**
- Delivery, Chat, Problem / Dispute.
- When pending and you created it: Send reminder (12h cooldown) and Link security (revoke / regenerate).

**Delivery, seller**
- Courier: prices → book.
- Rider: send instructions; voice call.
- Bus: photos and waybill, optional video → Mark as sent.
- Meetup: place + time → send.
- With an active shipment: picked up, enter buyer's code, I've arrived, cancel.

**Delivery, buyer**
- Show code.
- At the park (bus); I've arrived / Check the item (meetup).
- I received it → confirm.
- Report a problem.
- Open a dispute.

**Dispute** (also from Report issue)
- Open (reason + 20 characters).
- Respondent: Accept / Give my side.
- Raiser: Withdraw.
- Add evidence: photo or document.
- Message.

**Chat**
- Photo, Send.
- Off-platform payment text → red warning shown to both sides.

**Storefront**
- Locked rows → Verify ID / create a deal.
- Create.
- Badge (story + sticker), Share, Copy, Pause / Go live, Preview.
- Add / Edit / Remove listing.

**Public storefront** (/s/:handle)
- Buy safely → guest guard → limit gate → agreement details (pay).

**Payment link checkout** (/p/:handle/:slug)
- Shows the seller card.
- Pay → if signed out, sign up and come back → limit gate → agreement created → agreement details (pay).

**Profile**
- Rows open: Verify ID, Business, Storefront, Payment links, Refer & earn (Withdraw from ₦1,000), Levels, Seller badge, Wallet (Notify me).
- Also: Payout, Security, Terms, Privacy, Help (AVA chat with handoff and attachments), Rate (store), Verify a link.
- Pause / close → exit survey → offer / pause / close (signs out).

**Admin**
- **Overview:** KPIs link to their pages.
- **Transactions:** detail → reveal (audited), open delivery, unblock release, refund buyer, retry payout / change payout account, open user.
- **Disputes:** assign, request info, Release / Refund / Split (reason required, four-eyes above the staff member's refund limit). Evidence opens. Proof chain shows intact / broken.
- **ID & CAC:** approve (asks for the legal name) / reject.
- **Support:** playbooks, send, resolve.
- **Deliveries:** filter, note, park office confirmed, reveal phone.
- **Risk:** user lookup → freeze / unfreeze (four-eyes) / sign out everywhere.
- **Exceptions:** take, resolve.
- **Team:**
  - Invite.
  - People: role (four-eyes), refund limit, skills, overrides (four-eyes), suspend / reinstate / deactivate (four-eyes).
  - Approvals: approve / reject others' requests; Run your approved ones.
  - Audit log, insider risk.


---

# v6 · feature by feature (Flutter + Amplify, with the web reference app in `web/`)

Rules source of truth: `design_handoff_cleer_app/README.md` §4. Limits are **₦50k / ₦1m / ₦20m (account limits)**.

## F1 · Rules config  ✅
- **N** `packages/cleer_core/lib/config/cleer_rules.dart`: limits, fees, windows, dispute/payout timings, referral, the diaspora ₦50 check, `walletEnabled`, `inspectionWindow()`, `remindersFor()`, `urgencyPhase()`, `toLagos()`.
  - Export it from `cleer_core.dart`: `export 'config/cleer_rules.dart';`
- **N** `packages/cleer_core/test/cleer_rules_test.dart`. Run with `flutter test packages/cleer_core`.
- **N** `amplify/functions/shared/rules.ts`: the same values for every Lambda.
- **R** `amplify/functions/shared/limits.ts`: `TIER_LIMITS` now comes from `RULES.limits`.
- **R** `support-ai-agent/handler.ts`: the system prompt now states 24h / 2h / instant, the limits, the diaspora flow and the wallet's coming-soon status.

## F2 · Inspection windows, urgency card, perishable toggle  ✅
**Backend**
- **N** `amplify/functions/shared/inspection.ts` → `startInspection(client, agreement, actor, { deliveryMethod })`:
  - MEETUP → `PROCESSING_RELEASE` straight away.
  - Others → `READY_FOR_RELEASE`, with `releaseEligibleAt = now + window`, `inspectionWindowSec` stored and `remindersSent` reset.
- **R** `delivery-action/handler.ts` (`markDelivered`), `rider-gateway/handler.ts` and `courier-webhook/handler.ts`: the hard-coded 48h is replaced by `startInspection`.
- **N** `evaluate-deadlines/reminders.ts`: each reminder fires once (12h / 4h / 1h, or 1h / 15m for perishables). After downtime, only the most urgent point is sent.
  - Called from `handler.ts` in `autoRelease` mode.
- **R** `backend.ts`: the autoRelease schedule is now **every 5 minutes** (it was hourly), so the 2h windows and the 15m reminder are hit.
- **R** `data/models/agreement.ts`: adds `isPerishable`, `inspectionWindowSec`, `remindersSent[]` and `trustedPersonId` (trustedPersonId is for F6).
- `createAgreement` / `createAgreementFromLink` must accept and store `isPerishable`.

**App**
- **N** `agreement_details/widgets/delivered_item_card.dart`:
  - Colours by phase: green, amber or red. Paused and closed states are handled too.
  - Deadline in Lagos time, plus device time when the device isn't on Lagos time. Live countdown, shrinking bar, reminder chips.
  - Quick check (3 ticks). In the red phase, Report becomes a solid red button.
  - Footer saying the release can't be reversed.
- **R** `confirm_item_received_card.dart`: keeps the same API and now renders `DeliveredItemCard`.
  - Pass `sellerFirstName:` from the details screen: `agreement.counterparty(user)?.firstName`.
- **N** `create_agreement/widgets/perishable_toggle_tile.dart`.

**Snippets**
- Agreement (freezed, `packages/cleer_core/lib/models/agreement/agreement.dart`), then run `build_runner`. Also add the fields to the GraphQL selection sets.
  ```dart
  bool? isPerishable,
  int? inspectionWindowSec,
  List<String>? remindersSent,
  String? trustedPersonId,
  bool? autoReleaseBlocked, // if not already present from v5
  ```
- CreateAgreementState: `@Default(false) bool isPerishable`, plus `void setPerishable(bool v) => state = state.copyWith(isPerishable: v);` in the view model. Send it in the create input.
- Goods details step, under the delivery options (only when `category == physicalGoods`):
  ```dart
  PerishableToggleTile(value: state.isPerishable, onChanged: viewModel.setPerishable),
  ```
- Remove the old copy "…within 2 hours of delivery" (`ifYouHaveReceivedYourItem…`) from the ARB. The card's copy is inline; move it to `app_en.arb` before merging.

## Web reference app (`web/`)
- No build step: Preact + htm come in through an import map.
- **Run:** `cd web && npx serve .`
- **Test:** `node --test tests`
- **Files:**
  - `src/rules.js`: mirrors the rules.
  - `src/features/inspection/model.js`: the card logic, a pure function covered by tests.
  - `DeliveredCard.js`
  - `features/create/PerishableToggle.js`
  - `screens/*`
- The left panel switches screens and time zones. On the delivered card, chips jump to 20h, 8h, 2h and 5s left, and you can switch between standard, perishable and Gold seller.


## F3 · NIN or BVN (customer's choice)  ✅
- **R** `verify-identity/handler.ts`:
  - `idType` is NIN or BVN (default NIN).
  - NIN and BVN are hashed in separate namespaces (`BVN:` prefix), so dedupe works for both.
  - New error codes: `BVN_IN_USE`, `BVN_NOT_FOUND`, `INVALID_BVN`.
  - Stores `User.idType`.
- **R** `shared/providers/identity-provider.ts` and `dojah.ts`: add `verifyBvnWithSelfie` (Dojah `/api/v1/kyc/bvn/verify`). Generic HTTP adapter env: `IDENTITY_BVN_PATH`.
- **R** `data/models/kyc.ts`: `idType` enum is NIN | BVN. `data/resource.ts`: `verifyIdentity` gains the `idType` argument.
- **R** `ui/kyc/widgets/verify_identity_screen.dart`: NIN | BVN segmented control. Label, help code (*346# / *565*0#) and consent text (NIMC / NIBSS) follow the choice.
- **S** `cleer_api` KycRepository: add `String idType = 'NIN'` to `verifyIdentity(...)` and pass it in the mutation variables.

## F4 · Sign-up from abroad  ✅
**Backend**
- **N** `functions/cognito-custom-sms`: a Cognito CustomSMSSender trigger.
  - +234 numbers get SMS. Other countries get a WhatsApp OTP template. Email channel → Cognito email.
  - Wire it in `auth/resource.ts`:
    ```ts
    triggers: { customSmsSender: cognitoCustomSms },
    userAttributes: { 'custom:otp_channel': { dataType: 'String', mutable: true } },
    loginWith: { phone: true, email: true },
    ```
  - Then in `backend.ts`:
    - Create a KMS key, `senderKmsKey`, on the user pool.
    - `addEnvironment('KMS_KEY_ARN', key.keyArn)` plus a `kms:Decrypt` grant.
- **N** `functions/bank-check-webhook`: Lambda function URL for credits to the Cleer Verify collection account.
  - Name match ≥ 0.85 → PayoutDestination created, User.firstPayoutHoldUntil = now + 1h for a first bank (RULES.payouts.newBankHoldMs; a day, changedBankHoldMs, for a changed bank or after a recent password reset, see shared/new-bank-hold.ts), ₦50 refunded.
  - Mismatch → ₦50 refunded.
  - Idempotent on the inbound credit id.
- **N** `growth-action/v6-actions.ts`: `bankCheckStart` (issues the CLR-XXXX reference and returns the collection account), `bankCheckStatus`, `banks`.
- **R** `process-payouts/handler.ts`: respects `firstPayoutHoldUntil`, retrying on the next sweep.
- **R** `data/models/user.ts`: `idType`, `residence`, `countryIso`, `otpChannel`, `passkeyEnrolled`, the `privacy*` flags and `firstPayoutHoldUntil`.

**App**
- **N** `packages/cleer_core/lib/data/countries.dart`: 198 countries (flag, dial code, city, UTC offset) and `searchCountries()`.
- **N** `ui/auth/abroad/abroad_signup_screens.dart`: `AbroadDetailsScreen` (country, number, email, WhatsApp or email channel), `BankCheckScreen` (polls every 4s for up to 5 min), `SecureDeviceScreen` (Face ID required, account rules).
- **N** `domain/providers/v6/v6_providers.dart`: `abroadSignupProvider` (holds the Cognito attributes), `startBankCheck`, `bankCheckStatus`.
- **R** `routing/routes.dart`: `/signup/abroad` (public), `/signup/abroad/bank` and `/signup/abroad/secure`.
- **R** `router.dart`: `/policy/*` and `/t/*` are public in every auth state; the abroad setup steps are allowed after sign-in.

**Wiring snippets**
1. Phone step (`create_account_form.dart`), under the +234 field:
   ```dart
   TextButton.icon(onPressed: () => const AbroadSignupRoute().push(context), icon: PhosphorIcon(PhosphorIcons.globeHemisphereWest(PhosphorIconsStyle.fill)), label: const Text('Live outside Nigeria? Sign up with a foreign number')),
   ```
2. Create password view model, at `signUp`:
   ```dart
   final abroad = ref.read(abroadSignupProvider);
   userAttributes: { ...existing, if (abroad != null) ...abroad.cognitoAttributes },
   ```
   Also skip the +234 normalisation when `abroad != null`.
3. Verify phone screen: when `abroad?.channel == OtpChannel.email`, use `confirmSignUp` with the email code. The copy becomes "Sent by WhatsApp to …" or "Sent to {email}".
4. Registration success: if `abroad != null`, go to `VerifyIdentityRoute(redirectTo: '/signup/abroad/bank')` instead of Home, then `ref.read(abroadSignupProvider.notifier).cancel()` after SecureDevice.
5. Profile: save `residence: 'ABROAD'`, `countryIso`, `otpChannel` and `passkeyEnrolled` via the user update (owner-writable fields).
6. Urgency card: `DeliveredItemCard` already shows device-local time next to Lagos time when the device zone isn't Lagos.

## F5 · Bank picker (every Nigerian bank)  ✅
- **N** `amplify/functions/shared/banks.ts`: live Flutterwave `/banks/NG`, cached for 24h, with a CBN-coded fallback.
- **N** `cleer_core/lib/data/nigerian_banks.dart`: 54-bank fallback with types, plus `searchBanks()`.
- **N** `ui/common/pickers.dart`: `CountryField` and `BankField` (field, searchable bottom sheet with "N found" and an empty state, popular chips), plus `showCountryPicker` / `showBankPicker`.
- **S** Payout bank sheet: replace the 5 hard-coded chips with `BankField(bank: …, onChanged: …)` and use `bank.code` for name enquiry.
- **S** USSD list: extend it to the 17 banks with codes in the prototype (`ussdBanks` in `Cleer Prototype.dc.html`).

## F6 · Trusted person on the ground  ✅
**Backend**
- **N** `data/models/v6.ts`: `TrustedPerson` (stores the token hash only; 21-day expiry; status INVITED → OPENED → APPROVED, REPORTED or REVOKED) and the `TrustedLinkView` type.
- **R** `data/resource.ts`: registers the models and the `trustedLinkAction` mutation (API key).
- **N** `functions/trusted-link`: view · check · revealCode · approve · report · uploadUrl.
  - revealCode only works once all 3 checks are ticked. It issues a fresh 6-digit handover code and updates the Shipment hash.
  - approve writes BUYER_CONFIRMED to the proof chain. It releases only if `canRelease`; otherwise it starts the inspection window.
  - report requires a reason and photos (S3 `trusted/{id}/`), blocks auto-release, and notifies the owner.
  - Add it to the WAF rate rule.
- **N** `growth-action/v6-actions.ts`: `trustedCreate` / `trustedUpdate` (+234 validation, SMS link, revokes any earlier link), `trustedRevoke`, `trustedForAgreement`.
- `backend.ts`: `trustedLink.addEnvironment('VAULT_BUCKET', …)` plus S3 put/get grants. Set `PUBLIC_WEB_BASE=https://cleerpayments.com` on growth-action.

**App**
- **N** `ui/trusted/trusted_person_screens.dart`:
  - `TrustedPersonCard` (set up / saved / status strip / edit / remove).
  - `TrustedPersonSetupScreen`.
  - `TrustedLinkScreen` (public `/t/:token`, works on Flutter web).
- **R** `agreement_details_screen.dart`: the card shows for the buyer on physical goods while money is held. Routes: `…/details/:id/trusted`.
- **pubspec**: `http: ^1.2.0`. Serve the Flutter web build at `https://cleerpayments.com/t/*` and add `/t/*` to AASA / assetlinks.

## F7 · Receipts & statements  ✅
- **N** `growth-action/v6-actions.ts`:
  - `receipt`: amount, fee and who bore it, Cleer fee, paid with, delivery, status, total.
  - `statement(YYYY-MM)`: fundings, payouts, refunds and referral rewards, with money in / out / fees.
- **N** `ui/statements/statement_screens.dart`: `ReceiptScreen`, `StatementsScreen` (last 12 months), `StatementScreen`.
- **R** `agreement_details_screen.dart`: a "Receipt" button once funded. Routes: `…/details/:id/receipt`, `/profile/statements/:month`.
- **S** Profile → Preferences: add "Statements & receipts" → `const StatementsRoute().push(context)`.
- **PDF view + download** ✅
  - **N** `ui/statements/cleer_pdf.dart`: `CleerPdf.receipt(...)` and `CleerPdf.statement(...)`.
    - A4, Cleer header, amount card, detail table, total, escrow reference, footer with page numbers.
    - The statement is multi-page, with a navy table header that repeats on each page.
    - `CleerPdf.download` → `Printing.sharePdf`: Save to Files / Drive / WhatsApp on mobile, a file download on web.
  - **N** `ui/statements/pdf_view_screen.dart`:
    - `PdfViewScreen`: in-app viewer with zoom and pages, plus Download and Print in the app bar.
    - `PdfActions` button pair (**View PDF** / **Download**).
    - Both are added under the Receipt and at the top of each Statement.
  - **pubspec:** `pdf: ^3.11.1`, `printing: ^5.13.4`.
    - Bundle `assets/fonts/RethinkSans-Regular.ttf`, `RethinkSans-SemiBold.ttf` and `JetBrainsMono-Medium.ttf` (pubspec `flutter.assets`), so ₦ renders offline. Without them it falls back to Noto Sans over the network.
    - Never use the built-in Helvetica: it has no ₦ glyph.
  - **iOS:** nothing extra. **Android:** none needed for share. **Web:** works out of the box.
- **Monthly statement email** ✅ (scheduled job)
  - **When:** EventBridge `MonthlyStatementsSchedule` → `cron(0 6 1 * ? *)` = 07:00 Lagos on the 1st, covering the previous Lagos calendar month. 2 retries.
  - **N** `functions/monthly-statements`:
    - Pages through users 40 at a time and invokes itself with the next page token, so it is never near the 15-minute limit.
    - For each user it builds the statement, renders the PDF (PDFKit, Rethink Sans so ₦ shows) and sends an HTML + text email with the PDF attached through SES (raw MIME, `List-Unsubscribe` header).
    - Skips users who turned it off, have no email, have closed their account, or had no activity that month.
    - Idempotent: a `StatementEmail` row `{userId}#{YYYY-MM}` with SENT, SKIPPED_EMPTY or FAILED, so reruns and retries never double-send. Admins can read it (`statementEmailsByMonth` index).
    - Manual re-run: invoke with `{ "mode": "run", "month": "2026-10" }`. Add `"force": true` to resend.
  - **N** `shared/statement.ts`: one `buildStatement()` used by both the app and the email, so the numbers always match. Paginates fully. Tested in `statement.test.ts` (Lagos month boundary, year rollover).
  - **N** `shared/statement-pdf.ts`: server PDF in the same layout as the app's.
  - **growth-action:** `statementEmailGet`, `statementEmailSet`, `statementEmailSendNow` (async invoke; at most one send per user per minute).
  - **App:**
    - Statements & receipts gets an "Email me a monthly statement" toggle (on by default; disabled with a hint if there's no email).
    - Each statement gets an "Email me this statement" button.
  - **Models:** `StatementEmail` (v6.ts, registered); User gains `statementEmail` and `lastStatementSendAt`.
  - **Setup:**
    1. `cd amplify && npm i pdfkit @aws-sdk/client-sesv2 @aws-sdk/client-lambda && npm i -D @types/pdfkit`.
    2. Upload the static `RethinkSans-Regular.ttf` and `RethinkSans-SemiBold.ttf` (the same files as the app) to S3/CloudFront and set `FONT_REGULAR_URL` / `FONT_BOLD_URL`.
    3. SES: verify the `cleerpayments.com` domain (DKIM + SPF + DMARC) and request production access (out of the sandbox). Set `STATEMENT_FROM_EMAIL` (default `Cleer <statements@cleerpayments.com>`); `SES_CONFIGURATION_SET` is optional (bounce/complaint tracking).
    4. Test by invoking with `{ "mode": "single", "userId": "<your sub>", "month": "2026-10" }`.

## F8 · Policies + Data & privacy  ✅
- **N** `cleer_core/lib/data/policies.dart`: 14 plain-English documents, generated from the approved prototype copy (24h / 2h / instant, ₦50k / ₦1m / ₦20m, NIN or BVN, abroad sign-up, trusted person, wallet coming soon).
- **N** `ui/policies/policy_screens.dart`:
  - `PoliciesListScreen` (4 groups).
  - `PolicyReaderScreen` (public `/policy/:docKey`; link "Terms" / "Privacy Policy" on the password step to `tos` / `privacy`).
  - `PrivacyScreen` + `PrivacyRouteBody`: what others see (from the real user and tier), your data (export request → "Requested"), who we share with, choices (synced toggles), policy & deletion.
- **R** `routes.dart`: TermsAndPolicies and DataPrivacy now build the new screens.
- **N** `growth-action/v6-actions.ts`: `privacyGet`, `privacySet`, `dataExport` (creates a DataExportRequest plus an ExceptionCase so ops send it within 72h).

## F9 · Admin console  ✅
- **R** `apps/cleer_admin/lib/ui/pages/support_page.dart`: playbooks updated to the v6 rules. New: Inspection reminder, Dispute timeline, Refund timing, Signing up from abroad, Trusted person.
- **R** `support-ai-agent/handler.ts`: the system prompt carries the v6 rules (from F1).
- **R** `levels_screen.dart`: Silver is the standard 24h, Gold 12h. **R** `delivery_screen.dart`: confirmation toast for meetup vs 24h.

## Setup checklist (v6)
- **Secrets:** `BANK_CHECK_WEBHOOK_SECRET`, `WHATSAPP_API_KEY` (plus the existing ones).
- **Env:**
  - `BANK_CHECK_ACCOUNT_NUMBER`, `BANK_CHECK_BANK_NAME`, `BANK_CHECK_ACCOUNT_NAME`
  - `WHATSAPP_OTP_URL`, `WHATSAPP_OTP_TEMPLATE` (an approved Meta "authentication" template with a copy-code button)
  - `PUBLIC_WEB_BASE`
- **backend.ts:**
  - `trustedLink`, `bankCheckWebhook` (`addFunctionUrl({ authType: NONE })`, URL in outputs.custom), `cognitoCustomSms`.
  - autoRelease schedule every 5 minutes (done).
- **Compliance sign-off:** onboarding without a Nigerian SIM, the Cleer Verify collection account, the WhatsApp OTP template.
- **Then:** `flutter pub get && dart run build_runner build -d && flutter analyze && flutter test`, then `npx ampx sandbox`. Walk the click map plus: abroad sign-up (WhatsApp and email), bank check (match and mismatch), trusted person (approve, report, release permission, remove), receipt, statement, policies, privacy toggles and export.

## Web reference app
Screens: urgency card · perishable goods step · abroad sign-up (country picker, codes, ₦50 check, Face ID) · trusted person link · policies reader · receipt & statement with **View PDF** (in-app viewer) and **Download** (jsPDF; prints "NGN" because core PDF fonts lack ₦). Run with `cd web && npx serve .`; test with `node --test tests`.


# v7 · Cancellation & refunds

**Rules** (`amplify/functions/shared/rules.ts` → `RULES.cancellation`, `FEE_POLICY`, `refundBreakdown`; mirrored in `cleer_rules.dart` and `web_reference/src/rules.js`)
- **Nobody pays until both sides agree.**
  - Buyer-created agreements go to the seller first; the seller has 72h to accept.
  - Once the seller accepts, the buyer has 48h to pay. Seller-created requests, payment links and storefront purchases are paid straight away.
- **Before payment:** either side cancels instantly. Nothing is charged.
- **After payment:** one side asks to cancel, the other has 24h to agree.
  - If they don't reply, it goes to a **dispute**, never an automatic refund.
  - Agreed cancellations over ₦50,000 go to the admin review queue.
  - Once the item has shipped (or the service is marked done), the buyer can only get money back through a dispute.
- **Non-delivery:** delivery date = the agreed date, or 5 days after payment. Once the delivery date + 48h has passed and nothing has shipped, the buyer can cancel alone for a full refund.
- **2% payment fee (Flutterwave keeps it on refunds).** Refund = what the buyer paid − the fee, except:

| Reason | Buyer gets | Fee |
|---|---|---|
| BUYER_BEFORE_ACCEPT (legacy) / MUTUAL / dispute split | paid − fee | kept |
| SELLER_DECLINED / NOT_ACCEPTED (legacy pay-first only) | paid in full | Cleer absorbs |
| SELLER_NO_DELIVERY / DISPUTE_BUYER / PROHIBITED | paid in full | `FeeRecovery` → deducted from the seller's next payout |
| ADMIN | admin chooses | admin chooses |
| Promo (`feeWaived`) | paid in full | — |

**Backend**
- **N** `functions/shared/cancel.ts`:
  - `cancelOptions` tells the app exactly what this user can do.
  - Actions: `acceptAsSeller`, `cancelNow`, `cancelRequest`, `cancelRespond`, `cancelWithdraw`, `cancelNoDelivery`, `refundStatus`. They go through `growthAction`, so there's no new mutation.
  - `sweepCancellations` runs every 5 min via evaluate-deadlines: accept 72h, pay 48h, reply 24h → dispute, non-delivery notice.
  - `applyFeeRecoveries` is used by process-payouts.
- **R** `process-refund`:
  - Decides "paid" from a SUCCESSFUL charge. This fixes legacy pay-first agreements in AWAITING_RECIPIENT, which were never refunded.
  - Applies `FEE_POLICY` and creates the `FeeRecovery`.
  - **Reverts** any CANCELLED/REJECTED written by a client on a paid agreement without a server `cancelReason`, and raises an `UNAUTHORISED_CANCEL` exception.
  - Refund rows record `cancelReason`, `paidAmount`, `feeKept` and `feeRefunded`.
- **R** `process-payouts`: deducts open fee recoveries before paying a seller (always leaves ₦100+). Safe on retries.
- **R** `flutterwave-proxy/limit-guard`: `NOT_ACCEPTED` and `PAY_EXPIRED` block payment.
- **R** `flutterwave-webhook`:
  - Accepted buyer-created → FUNDED, and sets `fundedAt`/`deliverBy`.
  - A payment that lands after cancel/expiry is recorded and flagged for a full refund; the agreement is never re-opened.
- **R** `dispute-action` / `admin-action`:
  - Refund decisions set `cancelReason` (DISPUTE_BUYER or PROHIBITED).
  - `refund.issue` takes a reason plus fee options.
  - New: `cancel.approve`, `cancel.reject`, `fee.waive`.
- **R** `admin-query`: `cancellations` view (review queue with laundering signals, recent cancellations, open fee recoveries).
- **Models:**
  - Agreement gains server-only fields (participants can read, not write): `acceptBy`, `acceptedAt`, `payBy`, `fundedAt`, `deliverBy`, `cancelRequest*`, `cancelReason`, `cancelledAt`, `adminFeeToBuyer`, `adminRecoverFee`, plus the `agreementsByCancelRequestStatus` index.
  - **N** `FeeRecovery`.
  - Refund gains fee fields.
  - ExceptionCase kinds: `CANCEL_REVIEW`, `UNAUTHORISED_CANCEL`, `FEE_RECOVERY`.

**User app**
- **R** create flow: buyer-created → AWAITING_RECIPIENT and the share step (no payment at creation).
- **R** accept: the seller's Accept calls `acceptAsSeller` → the buyer gets "Seller accepted · pay now". Decline never calls it.
- **R** `markAsFunded` use case: AWAITING_FUNDING → FUNDED → IN_PROGRESS for both roles.
- **N** `ui/cancel/cancel_widgets.dart`:
  - `AgreementCancelSection`: waiting / pay now / cancel request (send, agree, decline, withdraw) / review / non-delivery.
  - `RequestCancelSheet`.
  - `startCancelFlow` for the top-bar Cancel button.
  - `CheckoutFeeNote` (on the payment method step).
  - `RefundStatusTile`.
- **N** `domain/providers/v7/cancel_providers.dart`.
- **R** receipt: cancelled reason, refund amount and status, and fee kept or refunded (on screen and in the PDF rows).

**cleer_api**
- **R** `AmplifyAgreementServiceClient.updateAgreement` strips the server-only fields from every client update. This avoids field-auth errors and stops the app nulling out `payBy`, `cancelReason` and the like after you regenerate models (`melos run amplify:models`).

**Admin console**
- **N** Cancellations page (permission `refund.issue`): approve/reject the review queue, waive fee recoveries, see recent cancellations.
- **R** dispute decision: a "Prohibited item" checkbox.
- **R** transaction refund dialog: reason + fee handling.
- **R** exceptions playbooks and support macros.

**Copy:** policies (Escrow → Cancelling, Fees → Refunds and fees, Refunds → Payment fee + Didn't arrive), the AI support prompt and the prototype KB/macros.

**Rollout**
1. Deploy the backend first. Old app builds that cancel a *paid* agreement directly are reverted and flagged (old builds can still cancel unpaid agreements).
2. Force-update the app (min version) before switching the create flow, so no old build keeps paying before acceptance. The webhook still supports legacy pay-first agreements already in flight.
3. Check the Flutterwave virtual-account expiry is ≤ 48h, so bank transfers can't land after `payBy`.
4. Test: create as buyer → seller accepts → pay → ask to cancel → agree (under and over ₦50k) → refund amount; no reply for 24h → dispute; delivery overdue → cancel & refund → seller's next payout is ₦fee lower.

## WhatsApp Send Funds

For the WhatsApp **Send Funds** handoff on testing, enable
`WHATSAPP_SEND_FUNDS_ENABLED=true` alongside the signed WhatsApp webhook.
Set `PUBLIC_WEB_BASE=https://testing.cleerpayments.com` and use the same
testing Meta sender and API credential as WhatsApp support. When a contact
sends “Send Funds”, the webhook replies with a Cleer sign-in link that
continues to the agreement form. The contact enters and reviews the deal in Cleer.

## Cleer Nearby search

The search shows active matching listings from verified Cleer sellers first ("On Cleer · protected").
When fewer than three Cleer sellers have the item, the app also shows up to three shops from
Google ("Nearby, not on Cleer") with Call, Directions and Pay via Cleer (a WhatsApp invite with
the buyer's sign-up link, sent from the buyer's own phone). To enable the Google results, store a restricted
Places API (New) key as a raw string in AWS Secrets Manager and set
`GOOGLE_PLACES_SECRET_ID` to the secret name or full ARN at backend deploy time.
Use separate testing and production credentials and set a Text Search quota in the
Google Cloud project. The public lookup and signed-in search Lambdas receive permission to read the key.
The field mask asks for the phone number and "open now", which bill at the Text Search Enterprise
SKU (rating, location and address alone would be Pro); drop those two fields from
`nearby-places.ts` to stay on Pro. Only Nigerian (+234) numbers are passed to the app.
A buyer who shares their location sends it rounded to two decimals (about 1 km); the same rounded point
biases the Google search and powers the 5, 10 and 25 km radius chips, which hide Cleer shops that shared
an area outside the radius. Shops that never shared an area still match by city.
After deployment, search for a product and city with no matching Cleer listings
and confirm that external businesses appear in the app with Google Maps attribution.

## Testing provider configuration

Run `scripts/deploy-testing.sh preflight` with the same provider settings you
plan to use for the backend deployment. The checks read secret metadata only.

- **Google Places** — After Google clears billing for `cleer-payments`, store the
  restricted Places API (New) key as plaintext in a dedicated testing secret in
  `eu-west-1`. Set `GOOGLE_PLACES_SECRET_ID` to its name or ARN. An example name
  is `cleer/testing/google-places`.
- **Dojah** — Set `IDENTITY_PROVIDER=dojah`. Testing defaults to
  `https://sandbox.dojah.io` and `/api/v1/ml/liveness`. For the Secrets Manager
  setup, supply `DOJAH_SECRET_ID` and `DOJAH_APP_ID`. Keep the existing testing
  `NIN_PEPPER`.
- **Fez** — Include `fez` in `COURIER_PROVIDERS` after configuring
  `FEZ_USER_ID`, `FEZ_PASSWORD`, and `FEZ_SECRET_KEY` as SecureString
  parameters under the backend app's Amplify `testing` branch. The deploy
  defaults to `https://apisandbox.fezdelivery.co/v1`.
- **Shipbubble** — Include `shipbubble` in `COURIER_PROVIDERS` with the testing
  `SHIPBUBBLE_API_KEY`. Supply the provider-confirmed `SHIPBUBBLE_CATEGORY_ID`
  and any `SHIPBUBBLE_SERVICE_CODES` once available.
