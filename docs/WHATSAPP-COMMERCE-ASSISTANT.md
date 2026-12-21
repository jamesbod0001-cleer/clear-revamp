# Cleer WhatsApp AI assistant — cumulative enhancement

Base: `449748987c89c9e63d2778200acec1b0c6511c9c`. This extends the Phase 1 seller text workflow documented in [WHATSAPP-SELLER-ASSISTANT.md](WHATSAPP-SELLER-ASSISTANT.md).

## Operating model

Cleer is a protected transaction intermediary, not a marketplace. Sellers acquire and negotiate with their own customers. A seller shares the link returned by MY SHOP (or a seller handle) in WhatsApp/Instagram. Buyers use the shared Cleer number with seller-specific context. The bot does not compare different sellers, acquire customer lists, send unsolicited marketing, or take payment directly in chat. Checkout and transaction records remain in Cleer's existing backend. No subscription or fee change is introduced.

The implementation uses existing Amplify Lambda, data models, WhatsApp provider, Cognito linking and Bedrock budget controls. No schema migration or new payment provider is required.

## New commands and examples

| Role | WhatsApp text | Result |
| --- | --- | --- |
| Buyer | SHOP adaeze-shop | Up to five available products from that exact published, verified seller only |
| Buyer | PRODUCT shoes under 35k | Available items in the active seller scope, budget in NGN; possible semantic suggestions constrained to those records |
| Buyer | DELIVERY / RETURNS / HOURS | Seller-published information; no invented policy |
| Buyer/seller | STATUS 7KQ3-M4PE | Own deal state, linked account required |
| Buyer/seller | TRACK 7KQ3-M4PE | Own active delivery status and last recorded update; not live GPS or ETA |
| Seller | MY SHOP | Own seller page; shareable WhatsApp deep link if chat number configured |
| Seller | MY LINKS | Own existing active payment links (up to five) |
| Seller | LOW STOCK | Own active inventory with stock 0–3 |
| Seller | SALES REPORT / SALES REPORT TODAY | Own deal activity for the Lagos calendar month/day |
| Seller | FOLLOW UP 9HT4-B7XB | Reviewable draft for own awaiting-acceptance/payment deal |
| Seller | DRAFT PROMO blue polo | Reviewable promotion for one unambiguous available owned listing |
| Anyone | AGENT | Existing human support handoff |

Phase 1's guided natural-language deal creation, Pidgin shortcuts, explicit confirmation, and existing payment, delivery, dispute and escrow lifecycle continue unchanged.

## Guardrails

- Public catalogue reads are allowed without linking only when the customer supplies a specific seller handle. Each listing is checked against both storefront and owner; unavailable items and bundles with insufficient component stock are excluded. Current listing prices are displayed; delivery/fees and availability are checked at checkout. No external links are provided by AI.
- The feature disables the legacy cross-seller discovery route on the WhatsApp assistant when enabled. It does not change the existing web/app discovery feature.
- Private transaction reads require the linked sender or recipient. The shipment must correspond to the active deal, the same buyer and seller, and not be a dispute return. No rider private contact details, private addresses or coordinates are returned.
- Business reports count only the requesting seller's records, scoped to the current Lagos calendar period. Gross deal value includes unpaid/cancelled deals and is explicitly not cash, revenue, profit, or a bank balance. Reads are bounded to 500 indexed records and labelled when incomplete.
- AI ranks candidate positions from a bounded list, or selects one of three promotion tone styles. Prices, links, identities and state come only from stored records. AI is not a financial decision-maker. If inference fails, catalog browsing and draft generation have deterministic fallback.
- Promotion and follow-up drafts are returned only to the requesting seller; no automated messaging, scheduled campaigns or subscriber data collection. Seller must review and share with intended consenting recipients.
- Existing consent, STOP, support, template windows, per-number session, cost and signature controls remain. New commerce requests are limited to 40/hour per number. One current session per number; no separate vendor WhatsApp Business number onboarding.
- No automatic charge, refund, payout, settlement or new financial permissions. Verification of real provider configuration, Nigerian regulatory readiness and financial controls remains an independent launch gate.

## Apply

Use the cumulative patch if starting from the original snapshot; use the incremental patch only if the exact original Phase 1 patch is already present. Never apply both.

```sh
git switch -c feature/cleer-whatsapp-commerce
git apply --check /path/to/cleer-ai-assistant-complete.patch
git apply /path/to/cleer-ai-assistant-complete.patch
npm ci
npm run typecheck:backend
npm run test:backend
```

Use `cleer-ai-assistant-after-phase1.patch` in place of the cumulative patch if Phase 1 has been applied. Review merge conflicts if the branch moved; never force-overwrite. The overlay is for review, not recommended as the primary application method.

## Test and stage

Both flags default false:
- `WHATSAPP_SELLER_TEXT_ENABLED=true` enables Phase 1.
- `WHATSAPP_COMMERCE_ASSISTANT_ENABLED=true` enables the new buyer/delivery, vendor catalog, business reporting and draft tools.

Enable only on a testing Amplify branch with the existing WhatsApp assistant, linking and webhook enabled as appropriate. Confirm public web base and sender; set existing `WHATSAPP_CHAT_NUMBER` to the international digits-only Cleer chat number to enable the seller share link. Confirm existing provider configuration, IAM/data access, environment size, model availability and budget. Use real staging handsets and test all commands with two synthetic isolated sellers and two buyers, including concurrent chats, out-of-stock and quote-only listings, expired discounts, relinking, unauthorized deal codes, support, STOP, model outages and provider timeout. Verify current checkout price, real provider sandbox confirmation, delivery status, dispute hold and reconciliation; do not use real money.

Roll back by setting both flags false and redeploying the test branch. Existing deals stay in the normal lifecycle. No credentials, live cloud calls, production deploy, GitHub changes or provider-side settings are included in this package.

## Chat gaps closed (21 Dec 2026)

Every keyword below is for a connected (linked) number; replies are in English and the Pidgin forms shown are understood.

| Send | What happens | Code |
|---|---|---|
| `ALL` (`MENU ALL`, `COMMANDS`, "wetin I fit do") | Everything the chat can do here, grouped Selling / Buying / Your shop / Riders / Help, with the word to send. Only switched-on services are listed. The "didn't understand" reply points to it. | `wa-bot/chat-tools.ts` |
| `PICKUP` (`PICKUP CODE`) | The seller's 4-digit rider pickup code for up to 3 paid deals with a booked rider, read through delivery-action `get` as the seller (the same rule as the app's delivery screen; never to the buyer). The "Rider pickup code" notice now says to reply PICKUP. | `chat-tools.ts`, `rider-web.ts` |
| A buyer's deal (Start a deal → I'm buying) with a seller not on Cleer | One invite to the seller naming the buyer's first name, item and amount, with how to opt out. One per deal (claimed), 2 a day per number, the buyer's daily invite cap, never to a number on the chat's STOP lists (`WAQUIET#`, `SHOPSTOP#`). Template `cleer_seller_invite` once approved, else SMS. | `deal-invite.ts inviteSellerToDeal` |
| A photo with caption `Ankara dress 25000` (optional stock: `… 25000 5`) | Preview, then YES publishes through storefront-action `upsertListing` as the seller (minimum price, new-seller cap, photo-ownership rule, search labels). The picture is kept in the seller's own `storefronts/<identityId>/` folder; JPEG/PNG/WebP only, 1.4 MB max, provider media hosts only, 20 a day. | `wa-bot/photo-listing.ts` |
| After `SHOP <handle>`: `ORDER 2` | The app's "Buy safely" (storefront-action `buyListing`, as the buyer; price from the shop), then the pay link. | `wa-bot/shop-orders.ts` |
| After `SHOP <handle>`: `OFFER 2 15000` | An offer below the shown price (≥30% of it). The seller is told (activity: app + WhatsApp). Seller: `ACCEPT`, `COUNTER 17000` (each confirmed with YES) or `DECLINE`; buyer answers a counter with `ACCEPT` / `DECLINE`. An agreed offer becomes a deal through createAgreement as the seller, to the buyer's number, paid into the seller's newest saved account. Offers live 48 h in the chat store (`WAOFFER#`); no stock is reserved. | `shop-orders.ts` |
| `DAILY ON` / `DAILY OFF` | 8pm Lagos summary on days with orders or payouts: new orders, money held, paid out today, low stock. Sent from the existing half-hourly restock run of evaluate-deadlines (only the 20:00–20:29 run), claimed once per seller per day, never after STOP. | `wa-bot/daily-summary.ts` |
| `AVA OFF` / `AVA ON` | vendorAiAction `pause`, and a new seller `resume` that only undoes the seller's own pause of a line Cleer already verified (a pause by Cleer stays). | `vendor-ai/service.ts` |
| `POSTS`, `APPROVE 1`, `SKIP 1` | The growth agent's drafted posts. APPROVE records `sellerApprovedAt` only; Cleer staff approval (operator `approve`) is still what queues a send. SKIP is the seller's `cancel`. | `chat-tools.ts`, `vendor-ai/service.ts` |

Wiring: `WA_PEERS` now also names storefront-action (and vendor-ai when `VENDOR_AI_ENABLED`, and `WHATSAPP_SELLER_INVITE_TEMPLATE` when set); the assistant may invoke both and write `storefronts/*`. evaluate-deadlines gets the assistant's records table and, with Termii notifications on, the template settings (`WA_TPL_DAILY`, else `WA_TPL_UPDATE`). Photos and ORDER/OFFER are on with `WHATSAPP_COMMERCE_ASSISTANT_ENABLED`. Tests: `amplify/tests/whatsapp-chat-gaps.test.ts`.

## Known scope limits

This is implementation-level source code, not evidence of successful live deployment. Seller-specific assistants are isolated sessions on one shared Cleer WhatsApp number. No standalone vendor-number onboarding, multi-draft workflow, background marketing automation, generative advertising visuals, inventory sync from third-party stores, or accounting/forecasting dashboards are introduced. The feature does not change the current mobile/web UI or the payment provider's checkout experience.
