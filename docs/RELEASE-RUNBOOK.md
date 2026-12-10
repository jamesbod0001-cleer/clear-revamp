# Cleer release runbook

Do these in order. Nothing here has been run yet: the code has only been tested offline, with fake AWS and Flutterwave.

## 1. Before the first deploy
**Environment variables (Amplify Console, every branch)**
- `AMPLIFY_DATA_BUSINESS_ENV`: `prod` on `main`, `sandbox` elsewhere. The build fails if it's missing.
- `IDENTITY_PROVIDER`, `MESSAGING_PROVIDER`, `COURIER_PROVIDERS`: real vendors in production. `mock` is refused at runtime in `prod`.
- `PINPOINT_APP_ID`: required on hosted branches, and the build fails without it. The current value is in the old `backend.ts`.
- `SENTRY_DSN`: a build setting (`--dart-define=SENTRY_DSN=...`). Empty turns reporting off.
- `CHECKOUT_REDIRECT_HOSTS`: hosts allowed as the hosted-card return page. Defaults to `app.cleerpayments.com,cleerpayments.com`.
- `SUPPORT_LLM_MODEL_ID` (default `anthropic.claude-opus-5-5`) and `SUPPORT_LLM_REGION` (default: the stack's region). AVA has no API key: it uses the function's AWS role, so enable the model in Bedrock model access in that account first.
- `AZURE_SPEECH_REGION` (the region of your Speech resource, all lower case, for example `northeurope` or `eastus`; Azure may close a region to new customers, so use whichever one the resource was created in) and optionally `AVA_VOICE_NAME` (default `en-NG-EzinneNeural`): Ava's own voice. Empty keeps the phone's voice.
- Leave `LOCK_CLIENT_ACCESS` unset and `MIN_APP_BUILD` at `0` until step 4.

**Secrets**
`FLW_PROD_CLIENT_ID`, `FLW_PROD_CLIENT_SECRET`, `FLW_SANDBOX_CLIENT_ID`, `FLW_SANDBOX_CLIENT_SECRET`, `FLW_SECRET_HASH`, `FLW_V3_SECRET_KEY`, `FLW_V3_WEBHOOK_HASH`, `HANDOVER_CODE_KEY`, `IDENTITY_API_KEY`, `IDENTITY_APP_ID`, `NIN_PEPPER`, `MESSAGING_API_KEY`, `MESSAGING_INBOUND_SECRET`, `WHATSAPP_API_KEY`, `SHIPBUBBLE_API_KEY`, `COURIER_MOCK_SECRET`, `BANK_CHECK_WEBHOOK_SECRET`, `AZURE_SPEECH_KEY`.
`AZURE_SPEECH_KEY` is the Azure Speech resource's key (free F0 tier). Set it to `none` to keep the phone's voice; the deploy fails if the secret is missing.
`FLW_V3_SECRET_KEY` and `FLW_V3_WEBHOOK_HASH` are for hosted card checkout. Point the v3 webhook at the same `flutterwave-webhook` URL. `HANDOVER_CODE_KEY` is new: use 32 or more random bytes. Keep it stable, because changing it invalidates live handover codes.

**Before you deploy:** back up production tables. Removing staff's direct model reads and adding field rules changes the API schema, so confirm the deploy plan on staging first.

## 2. Staging checks
Backend tests (`npm run test:backend`) cover the logic with fakes. These need real services:
- AppSync accepts the guard functions on the generated resolvers.
- Hosted card: the v3 endpoints work (`/v3/payments`, `verify_by_reference`, `transactions/:id/verify`, `transactions/:id/refund`), and webhooks arrive with `verif-hash`. Only `/v3/payments` is confirmed by Flutterwave's docs; the others are from memory.
- AVA: a real reply from Bedrock in the deployed region, tool lookups, handoff, and the Ask AVA button on each main screen.
- Conditional writes (`client.graphql` with `condition`) really fail when the condition doesn't hold.
- Bank transfer: the verified charge's `reference` equals the Transaction's. If not, those payouts hold with `CHARGE_NOT_BOUND_TO_AGREEMENT`.
- `/banks/account-resolve` returns `data.account_name` for real accounts, and `/direct-transfers` accepts `narration`.
- Full paths with two real users: seller accepts, buyer pays, deliver, inspect, release. Then dispute and split, each cancel route, milestones, meetup with handover code.
- As an ordinary user through the API: self-release, changing the bank account, forged Payout, reading another user's bank list. All must be refused.

## 3. Production deploy
1. Subscribe a watched address to `MoneyAlertsTopicArn`.
2. Create the first super admin with an authenticator app. Staff actions refuse anyone without one.
3. Point `customHttp.yml` at the web hosting. Host `/.well-known/` on both `cleerpayments.com` and `app.cleerpayments.com`.
4. Replace the Android fingerprints in `assetlinks.json` if the signing key changes.
5. Keep payout caps low, raising them only while daily reconciliation stays clean.

## 4. Closing direct client access (needs the upgrade period)
1. Release the app with the `clientWrite` gateway to both stores.
2. Wait until almost all active users have updated.
3. Set `MIN_APP_BUILD` to that build. Older apps now show the update screen.
4. Set `LOCK_CLIENT_ACCESS=true` and deploy. Direct writes and direct proof-file reads now fail.
Rollback: unset `LOCK_CLIENT_ACCESS` and redeploy.


## 5. Operations
**Alarms and what to do**
| Alert | Meaning | Action |
|---|---|---|
| `PAYOUT_BLOCKED` | Payout failed a money check | Read the exception case, check Flutterwave, then retry or refund |
| `PAYOUT_AMBIGUOUS`, `REFUND_AMBIGUOUS` | The provider's answer was unclear | Look up the reference in Flutterwave and set the row to match. Never resend first |
| `REFUND_BLOCKED` | Refund failed a money check | Check for payouts on the agreement |
| `FUNDING_REJECTED` | Payment doesn't match the agreement | Compare the charge and agreement; refund if the customer really paid |
| `PROXY_FORBIDDEN` | Call outside the allowlist | Occasional: ignore. Repeated: investigate the caller |
| `RECONCILE_MISMATCH` | More money out than in | Stop payouts for that agreement; treat as an incident |
| `RECONCILE_STUCK` | Waiting over 6 hours | Check Flutterwave and settle by hand |
| `REFERRAL_CREDIT_FAILED` | Reward not credited | Credit by hand after checking |
| `SUPPORT_AI_FAILED` | AVA can't reach Bedrock | Check model access and quota. AVA answers from its knowledge base or hands to a person meanwhile |

**Restore test:** restore one table from point-in-time recovery to a new table, compare row counts, then delete it. Do this before launch and every quarter.

**Key rotation**
- Flutterwave: rotate in the dashboard, update the secrets, deploy, then revoke the old keys.
- `FLW_SECRET_HASH`: update Flutterwave and Amplify together, then replay missed webhooks.
- `NIN_PEPPER`: move the old value to `NIN_PEPPER_PREVIOUS` first, or existing identities could register twice.

## 6. Needed from outside
- External pen test on staging, with critical and high findings fixed.
- SES production access with DKIM, SPF and DMARC for the sending domain.
- Real-device QA with `docs/HANDOFF.md`. iOS needs Xcode, which the build machine doesn't have yet.
- Counsel: escrow licensing, PCI scope, NDPA duties (DPIA, retention, processor agreements including Sentry and AWS Bedrock).
- Wallet stays off until a CBN-licensed partner, counsel and the pen test sign off.
