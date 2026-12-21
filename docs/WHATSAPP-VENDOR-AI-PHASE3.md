# Cleer — Phase 3 vendor AI implementation

Base snapshot: 449748987c89c9e63d2778200acec1b0c6511c9c. This is a cumulative implementation over Cleer_AI_Assistant_Complete.zip (the previous Phase 1–2 package).

## Scope and architecture

Cleer is a transaction intermediary, not a marketplace. The existing shared WhatsApp assistant and escrow, delivery, payment, dispute and authentication flows are unchanged. Phase 3 adds a separate Meta Cloud API vendor line worker, optional seller app and super-admin pages, and protected scheduled marketing and unpaid-deal reminders. Sellers bring their own customers.

- Dedicated vendor lines: an authenticated seller with a live, verified storefront requests a WABA ID, phone number ID and international number already on their shop. Staff manually verify the seller's ownership/permission to use that business number in Meta Business Manager, authorize the Cleer vendor app/system user to access the WABA, then activate through Cleer. The backend verifies the account/phone association through Meta and checks the current shop and phone. A phone ID cannot be assigned to two vendors or to the shared Cleer number. Onboarding is deliberately staff-assisted, not self-serve Embedded Signup. For reassigning/removing a phone, pause and follow an independently reviewed migration/revocation procedure; the pilot does not auto-transfer bindings.
- Dedicated signed Meta webhook: scopes each event by WABA + phone ID, accepts only registered lines, and uses a separate vendor control table. Buyer queries are always scoped to that seller's public catalogue. Semantic fallback uses the existing constrained candidate-index ranking pattern and a separate metered Bedrock budget. No private payment/deal execution, seller account linking, cross-seller search or staff PIN workflow occurs on a vendor line. Those remain on the existing shared Cleer number and authenticated app.
- Consent: BUYER sends START OFFERS or REMIND ME AAAA-1111 to the registered vendor line. Reminder consent requires an existing unpaid Cleer deal belonging to that seller and the buyer's verified phone matching the inbound sender. STOP opts out of both, including when paused. MENU resumes after AGENT paused the bot. This does not import or purchase contact lists. For human handoff, staff must have a configured vendor-side Meta inbox/support process; this implementation pauses the bot but does not synchronize vendor chats into the central staff inbox. Only hashes/consent metadata and needed opted-in phone numbers are kept; ordinary non-consenting lead metadata TTL is 30 days, consent metadata 180 days, opt-out evidence 365 days, with actual send eligibility expiring sooner. TTL deletion is asynchronous.
- Seller interface: My storefront > WhatsApp business assistant, gated by app compile-time flag. Request connection, pause, schedule draft, review results, cancel outstanding campaign, view business insights. Only authenticated owner's data is served by vendorAiAction (AppSync); owner is taken from Cognito identity, never payload.
- Administration: Vendor AI page under Admin, gated by the same app flag. Super-admin with existing team permission and staff authentication may inspect, verify/activate, pause, approve and monitor or change the global kill switch. Existing staff reason and audit policy apply. Direct IAM operator invocation also exists for controlled incident recovery; restrict Lambda Invoke permission and configure CloudTrail Lambda data events for attribution. Do not grant direct invocation to customers.
- Campaigns: seller creates a draft with selected listing or unpaid deal and a date/time (Nigeria time). The exact message preview comes from fixed Meta template + current verified record parameters. A super-admin approves; the system snapshots up to 40 opted-in recipients, checks template approval/category/body, and creates one queue/job record each atomically. Changed product/name/deal details invalidate the reviewed draft. The worker uses indexed queue reads, re-checks seller eligibility, campaign/consent/recipient/deal state, current template, and consumes a single reminder or weekly offer allowance. A claim, daily budget update and consent/version check commit atomically before provider request. After a timeout or crash post-claim, the send stays unknown/claimed for review, never retried automatically. Provider acceptance is not handset delivery. Signed matching status receipts can promote the delivery state.
- Advanced reports: eight consecutive seven-day deal creation cohorts (WAT), funded and released count, funded conversion among created deals, gross NGN released deal face value, aggregate lead consent/handoff counts, and a simple next-week funded-deal moving average when data is sufficient. No actual cash, profit, bank settlement, web-visit conversion, inventory demand prediction or ML revenue forecast is claimed. Results are clearly partial if bounded reads are incomplete. Campaign status metrics report acceptance/unknown/delivery/read/failure, not attributed conversions or actual cash.
- AI and provider controls: separate DynamoDB vendor store with point-in-time recovery, encrypted data, conditional claims, dedupe, bounded reads; 30 inbound replies per contact/hour, max 10 drafts per seller/day, 40 campaign contacts, max 100 scheduled provider claims/day, 08:00–20:00 WAT send hours, at most one marketing offer per recipient/seller/week and opt-in no more than 90 days old. The independent managed Bedrock allowance is $1/day conservative reservation, with the existing listing pool share. Actual Meta charges are separate; there is no new seller subscription or fee change. Default global control is OFF, and the environment flag also defaults OFF. CloudWatch alarms publish to a separate operations SNS topic; subscribe the approved team destination in staging.

## Apply

Choose ONE patch depending on what is already applied. If starting from the original uploaded main, use cumulative patch. If the exact previous Complete package is applied, use incremental after-complete patch. If only Phase 1 is applied, use after-phase1 patch.

```sh
git switch -c feature/cleer-phase3-vendor-ai
git apply --check /path/to/cleer-phase3-cumulative.patch
git apply /path/to/cleer-phase3-cumulative.patch
npm ci
npm run typecheck:backend
npm run test:backend
```

Review any branch drift before merging. Overlay files are review material, not a substitute for conflict checking.

## Staging configuration (do not use real money or production recipients)

1. Set `VENDOR_AI_ENABLED=true` only for the test Amplify branch. Configure `PUBLIC_WEB_BASE` as the test HTTPS site origin, `VENDOR_AI_GRAPH_VERSION` as a supported version actually configured for the vendor Meta app, and the existing shared `WHATSAPP_PHONE_NUMBER_ID` so it is excluded.
2. Set the Amplify secrets `VENDOR_AI_APP_SECRET`, `VENDOR_AI_VERIFY_TOKEN` (random 32+ characters) and `VENDOR_AI_ACCESS_TOKEN` with the appropriate granted Meta business assets and privileges. Keep the vendor app separate from the shared Cleer number. Never put tokens in a seller form, source, GitHub or logs. Staff grant access to each vendor WABA in Meta before activation; request registration alone is not proof of ownership.
3. Deploy staging, obtain `vendorAiWebhookUrl` from Amplify outputs. Set it as the vendor Meta app callback and subscribe to messages on authorized WABAs. Confirm Meta verification. Verify app and WABA configuration and delivery receipts using test numbers.
4. Create the following exact body-only templates in each WABA, in en_US. Send automation remains blocked unless Meta reports the exact template approved with the intended category. Meta may decline or reclassify a template; do not bypass that decision.
   - cleer_vendor_offer_v1 — MARKETING: New from {{1}}: {{2}}. View the seller page: {{3}}. Reply STOP to stop offers.
   - cleer_vendor_reminder_v1 — UTILITY: You requested a reminder from {{1}}. Review your Cleer deal: {{2}}. Reply STOP to stop reminders.
5. Build both Flutter apps with `--dart-define=CLEER_VENDOR_AI=true` for the matching staging environment. Verify the seller My storefront menu and Admin > Vendor AI menu. Do not ship the UI flag while the environment is disabled.
6. Staff verifies ownership/permission, seller requests connection in their app, super admin inspects seller ID and activates. Open the global switch only after confirming staging test recipients, limits, templates and consent.

Operator recovery via a narrowly scoped IAM role (normally use admin screen):

```sh
aws lambda invoke --function-name "$VENDOR_AI_WORKER" --cli-binary-format raw-in-base64-out \
  --payload '{"mode":"vendor-ai-operator","action":"monitor","payload":{"reason":"Inspect staging metrics"}}' result.json
```

Worker name is the VendorAiWorkerName stack output; other operations are switch (boolean enabled), inspect/activate/pause (ownerId), approve/campaignMetrics (ownerId,id), reason compulsory. CLI direct invocation is a privileged break-glass path; route it through CloudTrail and IAM policy. Staff approval is NOT proof of regulatory compliance or vendor consent by itself.

## Acceptance tests and production gates

- Two separate verified sellers/WABAs, independent buyer sessions; spoof another WABA/phone, malformed signature, seller payload owner injection, vendor line asking for a payment, data leakage, shared-number regression. Verify Meta number ownership and WABA permissions.
- Buyer opt-in, repeated opt-in, STOP before/after approval, STOP while paused, out-of-order message, handoff MENU, verified phone changed, seller frozen, storefront phone changed, product changed, approved template changed, paid/cancelled deal, no scheduled message outside WAT hours or without explicit consent.
- Replay webhook, concurrent sweeps, competing campaign send, provider timeout, unknown provider error, delivery receipt arriving before API response, worker crash after claim, Lambda/API latency and webhook retry handling. In-flight Meta requests cannot be recalled after an emergency pause; no automatic retries on ambiguous provider calls. Under extreme webhook batch/traffic conditions, test actual provider acknowledgment latency before enabling, and add a separate async ingress queue if needed.
- Test queue budget limits, model budget outage, actual Meta message charges, alerts delivered to approved SNS destinations, and worker role cannot mutate financial models or access shared account-linking table. Validate DynamoDB encryption, backups, least privilege, data retention and deletion process.
- Validate app UX, full Amplify typecheck and schema synthesis/deploy, real Meta API/template responses, test payment provider, escrow reconciliation, load/chaos and security review. Test Nigerian phone formatting (store must save international digits) and actual WAT scheduling. No production, live provider, financial or Flutter device testing was performed here.
- Roll back: turn global switch off; pause individual vendor lines as necessary; set environment flag false, redeploy and remove UI compile flag. Keep durable records for reconciliation/audit. Queued work is not automatically re-approved or sent while disabled. If eventually enabling again, inspect/cancel old campaigns first. Revoke vendor app permissions in Meta where appropriate. Existing Cleer shared assistant and current deals remain on their normal lifecycle.

## Seller controls in the Cleer chat (21 Dec 2026)
From the shared Cleer WhatsApp chat, a connected seller can send `AVA OFF` (seller `pause`, now marked `pausedBy: SELLER`), `AVA ON` (new seller `resume`: only a line that Cleer verified and activated, paused by the seller, with shop and number unchanged; a pause by staff is marked `pausedBy: CLEER` and cannot be undone by the seller), `POSTS`, `APPROVE <n>` (new seller `sellerApprove`: records `sellerApprovedAt` on a DRAFT; nothing is queued until a super-admin approves as before) and `SKIP <n>` (seller `cancel`). The assistant calls vendorAiAction as that seller (identity sub), listed in `WA_PEERS` only when `VENDOR_AI_ENABLED=true`.

## Explicit scope limitations

This is a production-oriented, source-level implementation for the bounded pilot, not a certified production system. Native Meta Embedded Signup, arbitrary standalone vendor credentials/Termii vendor devices, true abandoned *cart* tracking (no cart event model exists in base), campaign attribution and general-purpose generation of unrestricted marketing copy/graphics, fully integrated vendor human support inbox, and high-volume campaign audience pagination are not added. Unpaid-deal recovery is implemented instead of pretending that catalog browsing is a checkout or cart. Vendor ownership verification and permissions require staff action in Meta. The built-in analytics provide transparent cohort indicators and simple forecasting, not accounting or machine-learning forecasts. No live credentials, provider calls, deployment or GitHub push took place.
