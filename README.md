# Cleer: full codebase (user app + admin console + backend)

This is `jamesbod0001-cleer/clear-revamp@main` with every v1–v6 change from the design merged in, plus the new admin console. Copy it over the repo, or diff it against `main`.

```
amplify/                 AWS Amplify Gen 2 backend (data models, 30+ Lambdas, schedules)
apps/cleer_user/         Flutter app: iOS, Android, web (cleerpayments.com/a/*, /t/* links)
apps/cleer_admin/        Flutter web operator console (same backend, ADMIN Cognito group)
packages/cleer_core/     models, rules config (limits, windows, fees), countries, banks, policies
packages/cleer_api/      GraphQL/REST repositories
packages/cleer_ui/       design system (Rethink Sans, colours, components)
web_reference/           no-build Preact reference of the v6 screens (behaviour spec)
docs/HANDOFF.md          what changed in each version, click map, setup checklist
```

## Product rules (single source: `packages/cleer_core/lib/config/cleer_rules.dart` + `amplify/functions/shared/rules.ts`)
- **Account limits:** ₦10,000 phone-only · ₦1,000,000 NIN or BVN · ₦20,000,000 registered business (CAC).
- **Inspection window after delivery:** 24h standard · 2h perishable · in-person handover releases instantly. Buyer reminders at the half-way point and 1h before release.
- **Sign-up from abroad:** any of 198 countries, codes by SMS/WhatsApp/email, ₦50 bank-name check, Face ID / fingerprint.
- **Cancelling:** nobody pays until both sides agree (seller accepts → buyer pays within 48h). After payment: ask the other side (24h) or dispute. Agreed cancels over ₦50k are reviewed.
- **2% payment fee:** kept when the buyer cancels by choice or both agree; refunded and recovered from the seller when the seller is at fault.
- **Wallet:** off (`walletEnabled=false`) until a CBN-licensed partner is chosen.

## First run
```bash
dart pub global activate melos
melos bootstrap                    # pub get for the whole workspace
melos run generate                 # riverpod / freezed / go_router / json (*.g.dart are gitignored)
cd apps/cleer_user && flutter gen-l10n && cd ../..
cd amplify && npm i && cd ..
npx ampx sandbox secret set NIN_PEPPER   # + every secret in docs/HANDOFF.md "Setup checklist (v6)"
melos run amplify:sandbox          # deploys a personal backend and writes amplify_outputs.dart
melos run amplify:admin:outputs    # same backend config for the admin console
```

Run:
```bash
cd apps/cleer_user  && flutter run
cd apps/cleer_admin && flutter run -d chrome
```

Checks before merging:
```bash
melos run analyze
melos run test
npx tsx --test amplify/functions/shared/*.test.ts
cd web_reference && node --test tests/
```

## Before production: things only you can do
1. **Localisation:** `.arb` files weren't readable from GitHub. Merge `apps/cleer_user/lib/ui/core/localization/arb/app_en.additions.arb` into your `app_en.arb`, then delete the additions file.
2. **Secrets and providers:** identity (NIN/BVN), Flutterwave, Termii/WhatsApp, the bank-check webhook secret. See docs/HANDOFF.md.
3. **Email (SES):**
   - Verify the `cleerpayments.com` domain (DKIM/SPF/DMARC) and request production access.
   - Host `RethinkSans-Regular.ttf` and `RethinkSans-SemiBold.ttf` (from `packages/cleer_ui/assets/fonts/Rethink_Sans/`) on S3 and set `FONT_REGULAR_URL` / `FONT_BOLD_URL` for the monthly statement job.
4. **Admin access:** create the `ADMIN` Cognito group and add operators. Host `apps/cleer_admin/build/web` on a separate subdomain (e.g. `ops.cleerpayments.com`).
5. **Deep links:** serve `/a/*`, `/p/*`, `/t/*` from the Flutter web build. Update `apple-app-site-association` and `assetlinks.json`.
6. **AWS WAF:** add the rate-based rule on AppSync (docs/HANDOFF.md → v3).
7. **Licensing:** confirm with counsel that holding funds in escrow through Flutterwave is covered. The wallet stays off until then.
8. **QA:** walk the full click map in docs/HANDOFF.md on a real iOS and Android device against a staging backend.

## Scheduled jobs (`amplify/backend.ts`)
| Job | When | What |
|---|---|---|
| evaluate-deadlines (auto-release) | every 5 min | releases after the 24h / 2h window, buyer reminders, cancellation deadlines (accept 72h · pay 48h · reply 24h · non-delivery) |
| evaluate-deadlines (daily) | 09:00 Lagos | nudges and dispute deadlines |
| process-payouts | every 5 min | pays sellers (minus any fee recoveries); handles split decisions and refunds; idempotent |
| monthly-statements | 07:00 Lagos on the 1st | emails each active user a statement PDF; idempotent per user + month |
