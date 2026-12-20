# Cleer WhatsApp seller assistant — phase 1

## Scope
Cleer is the transaction intermediary, not a marketplace. Sellers find and negotiate with buyers on their own channels. The existing shared Cleer WhatsApp assistant is extended (not replaced) so a linked seller can describe an already agreed sale and prepare a protected deal with one buyer. No new marketplace, cross-seller recommendation engine, separate model, subscription charge, payment provider or data table is introduced.

Base snapshot: clear-revamp main, 449748987c89c9e63d2778200acec1b0c6511c9c.

## Existing architecture retained
- Flutter user/admin apps, AWS Amplify Gen 2, Cognito, DynamoDB, existing WhatsApp webhook and assistant Lambdas.
- Existing Bedrock budget/model selection, voice extraction, account linking, per-number sessions, human support routing, app-side createAgreement and invite functions.
- Existing checkout, transaction lifecycle, delivery, escrow, payout, refunds and disputes. No changes to their financial policies, 2% payment fee, release/inspection window, licensing holds or KYC controls. No app download is required to message the bot; account linking and appropriate authenticated checkout still apply. Do not promise registration-free payment unless separately verified in staging.

## New behavior
With `WHATSAPP_SELLER_TEXT_ENABLED=true` on the assistant function (default false):
1. A linked seller texts “I just sold Ngozi a dress for 25k. Her number is 0806 123 2210.”
2. Existing Bedrock extraction receives the sanitized text, not the locally detected phone. It extracts a proposed item and amount. Only values supported by the original text survive existing validation. If extraction is unavailable, the guided flow asks the seller. The seller sees extracted details with the phone masked. No record or payment is created.
3. The seller chooses goods/service, confirms the fee payer, fills any missing price/phone, chooses the delivery timeframe and saved payout account. The model does not pick these. A separate delivery fee is not calculated from free text.
4. The existing final review shows price, fees, buyer/seller totals, masked phone, due date, payout account. Only an explicit confirmation with the current random review ID calls existing createAgreement as the linked seller. A different inbound message ID cannot reuse a claimed confirmation. Revised reviews receive a new ID.
5. On success the current deal sharing/invite flow runs. No automatic charge, refund, release, or settlement is authorized by the text model. An ambiguous create result tells the seller to check My deals before retrying.
6. Linked buyers and sellers can type “Buyer don pay?”, “Where is my order?”, “My deals”, “My receipts”, “I want to pay”. These open the user's own deals/eligible action lists; they don't execute payments or release money.
7. Existing voice, support, onboarding, pay-code, rider and optional product-discovery flows remain unchanged. The new feature does not use product discovery. Existing discovery remains a business-scope decision; review it independently if it conflicts with Cleer's intermediary positioning.

## Safety and operational boundaries
- The source number must already be securely linked through Cleer. No lookup by a self-asserted seller ID. Text draft owner is checked again on each turn; cross-account stale drafts are discarded.
- No direct bank/card credential collection by the text extraction path, no provider calls from the model, no direct fund movements.
- Existing outbound, template-window, webhook signature and financial controls remain in place; this patch is not a certification of those controls.
- Text drafts are limited to 600 characters, 20 starts per number/hour, and existing Bedrock shared inference budgets. Current menu and staff routing are respected. The structured flow still works when the model is down.
- Review claims use existing DynamoDB conditional writes with the current 2-day claim TTL (longer than 30-minute session lifetime). This protects replay of one confirmation; it does not make all existing conversation/session writes globally serialized or guarantee distributed exactly-once order creation across a new draft. If a create response is uncertain, inspect My deals and logs before re-creating.
- No seller storefront account connection or autonomous sales across external vendor numbers in this phase; sellers use one shared Cleer number. No support for multiple simultaneous drafts on one phone yet (one current session per linked number). Customer communications are subject to existing consent/template policies.
- Retain current human oversight for risk, disputes, and financial exceptions. No production or real customer activity is tested or authorized here.

## Apply and run
From the root of the Git repository at the supplied base snapshot:
```sh
git switch -c feature/cleer-ai-assistant
git apply --check /path/to/cleer-seller-assistant.patch
git apply /path/to/cleer-seller-assistant.patch
npm ci
npm run typecheck:backend
npm run test:backend
```
If the main branch has moved, review/merge the patch rather than forcing application. The package also contains an overlay of changed files for review, but the patch is preferred so conflicting edits are not silently overwritten.

## Staging acceptance / rollout
- Confirm existing branch deployment flags, Meta/Termii sender, webhook verification and current billing/template configuration (the uploaded documentation records earlier disabled states; user's account configuration does not prove the deployed environment is ready).
- Enable only on a dedicated testing branch whose existing WhatsApp assistant is already enabled and configured. Add `WHATSAPP_SELLER_TEXT_ENABLED=true` in that branch's Amplify environment. The new flag defaults off. Check Lambda environment variable size (existing function documents a 4 KB limit).
- Confirm no unintended changes to provider credentials, billing, custody, live payment switches or other branches.
- Run the test commands. Use synthetic sellers A and B, their separate buyer identities, synthetic saved payouts and a payment sandbox. Test plain text, Pidgin phrases, missing data, fee choices, cancel/back, replay/stale confirmation, concurrent same-draft confirmation, account relink, app-side refusal and no-model fallback. Verify buyer cannot see seller-only data and seller A cannot read seller B orders; ensure buyer receives the intended invitation only.
- Confirm a controlled message on a test handset, payment verification through provider sandbox, delivery and escrow release using existing inspection policy, dispute hold and operator handoff. Verify model latency, per-sale AI costs, rate limits and ledger reconciliation with Cleer's existing engineering audit.
- Roll back by setting the new flag false and redeploying the testing branch; existing backend flows remain available. Already initiated deals follow their normal lifecycle. Never delete transaction or ledger records to roll back.

## Next phases
Pilot with a small opt-in seller group before wider release. Add consent-based richer seller-specific conversation assistance, multi-draft workflow, buyer tracking shortcuts, payment-link integration where appropriate, and logistics status only after acceptance. Establish actual conversion and transaction unit economics before altering fees. Custody, licensing and financial readiness are separate launch gates.
