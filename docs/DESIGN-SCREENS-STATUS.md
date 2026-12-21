# Design screens: pages 2 to 9

This branch builds the screens of the "Cleer app flows" design that a check on 8 Dec 2026 found partly built or
missing, on every page except page 1 (Getting started), which pull requests #4 and #5 cover.

Of those 127 screens:
- 91 are built and wired to real data.
- 35 are built but still lack some backend (listed below). Signed-in users see only what is real. Preview mode
  shows the whole design.
- 1 is not built: Web-Home. It is Home's wide layout, which belongs with the Home work in #4.

New screens share one page shape, `lib/ui/common/flow_page.dart`: back, title, Listen (reads the page aloud), a
Pidgin/English switch, the content, and the main button. Strings are in `app_en.arb` with a prefix per area (`svc`,
`buy`, `buy2`, `sell`, `xtra`), most with a Pidgin version. Figures come from `CleerRules`, mirrored in
`amplify/functions/shared/rules.ts`. Preview data is in `lib/domain/providers/guest/sample_*.dart`.

## Deploy order

The backend must be deployed before this app build. New fields:
- `Agreement.paymentIssue` and `Agreement.orderTerms`
- `Dispute.awaitingReturn`
- `Shipment.riderDeclinedAt`
- `ProductRequest.kind` and `ProductRequest.spec`
- pay code fields on payment links, and new `PhotoMark` and `BringInvite` tables
- `Storefront.hideSoldOut`, `reachKm` and `offerPickup`

The app's dispute query now asks for `splitPercentToSeller`, `decidedAt` and `awaitingReturn`. The WhatsApp rider
chat stays off until `WHATSAPP_RIDER_CHAT_ENABLED=true`.

## Page by page

### 2 · Buyer journey (41: 36 built, 5 partly)

**Built:**
- **Both sides of a deal:** Both-1 to Both-5 for the buyer and the seller. A money strip and a "{name} sees" mirror
  on the deal page.
- **Paying:** Pay-1-Confirm and PayPath-Foreign.
- **Payment problems:** Edge-USSD-Timeout, Edge-Pay-Debited, Edge-Pay-Name, Edge-Pay-Under, Edge-Pay-Over and
  Edge-Pay-Reversed. The payment webhook now records each of these on the deal (`shared/payment-issue.ts`).
- **Delivery:** Edge-Del-See-First, Out-Courier, Edge-Del-Lost, Edge-Del-Late and Edge-Del-Return.
- **After a dispute or complaint:** Edge-Dispute-Decided, and Complaint (a form that opens a staff case with a
  number).
- **Scams:** Scam-Fake-Staff, Scam-Link and Scam-Fake-Alert.
- **Find:** Nearby, Nearby-Service, Find-Edit, Find-Edit-Service, Find-Ask and Find-Quotes.
- **Checking and coming back:** Trust-Verify and Back-2-Reorder.

**Partly built:**
- **Fee-2-Checkout:** "free for your first deals" isn't built, because fee waivers are retired.
- **PayPath-OPay:** still hidden until the server reports OPay as switched on.
- **Edge-Limit-Mid:** "Accept anyway" is built, but it holds the whole payout, not part of it, until the part over fits within a day's limit (`shared/over-limit-hold.ts`). The payout engine pays a deal in one transfer, so paying the part within the limit first needs payout-engine work.
- **Back-3-Reminders:** "Dates you might want" shows in preview only.
- **Back-4-Notifications:** pushes are reworded, but the four designed messages need data that doesn't exist yet.

### 3 · Abroad and family (13: 10 built, 3 partly)

**Built:**
- Abroad-Buying.
- The six address forms (Addr-*), driven by one table per country. The server checks postcodes too.
- Abroad-5-Proof, Out-DHL and Abroad-10-Protect.

**Partly built:**
- **Abroad-2-Seller:** the live proof photo with today's code shows in preview only.
- **Abroad-6-Track:** carrier scans show only when the courier sends events.
- **Abroad-7-Customs:** the "held at customs" state needs a carrier feed.

### 4 · Seller journey, with Guard-9-Staff (31: 23 built, 8 partly)

**Built:**
- **Pay codes kept honest:** Guard-1 to Guard-8, plus Guard-9-Staff, a new "Pay codes" queue in the operator
  console.
- **Pay buttons:** PayBtn-1, PayBtn-3, PayBtn-4 and PayBtn-5 (the public `/pay` route), and Pay-Link-Detail.
- **Getting paid:** Cash-4-Coming and Edge-Payout-Failed.
- **Bringing customers:** Bring-2, Bring-3 and Bring-4.
- **Running the shop:** Fee-1-Plan, Biz-Customers, Store-Location and Trust-Share.

**Partly built:**
- **QR-Scan:** there's no in-app scanner, because the repo has no scanner package.
- **PayBtn-6 and PayBtn-7:** paying without an account isn't built.
- **PayBtn-8:** sales by channel only.
- **Cash-1:** "at the door" and "deposit first" aren't built.
- **Cash-3:** the payout at pickup itself is off.
- **Bring-1:** the fee-free reward is counted but not granted.
- **Biz-Autopilot:** "book a courier when paid" isn't built.

### 5 · Service providers (20: 9 built, 11 partly)

**Built:**
- **Setting up:** Svc-1-Work, Svc-2-Prices, Svc-4-Book and Svc-5-Today.
- **Deposits:** Dep-1-Kind and Dep-2-Setup.
- **Jobs in stages:** Biz-Quote, Stage-Edit and Svc-7-Tailor.

Deposits and staged jobs are real milestone deals. Their terms are checked by `shared/order-terms.ts` and the rules
in `config/order_terms.dart`.

**Partly built**, all because of the payment engine's limits:
- **Svc-3-Poster:** no SMS short code.
- **Svc-6-Collect:** no 4-digit service code.
- **Svc-8-Money:** no nightly payout batch.
- **Biz-Bookings:** no per-seller no-show setting.
- **Dep-3 to Dep-7:**
  - The customer pays the whole price up front. The deposit isn't paid first with the balance on collection.
  - A stage isn't released by date on its own.
  - There are no automatic reminders.
  - The cancellation tiers aren't enforced in `cancel.ts`.
- **Svc-9-WhatsApp:** the voice note works in the app, not yet in the WhatsApp bot.
- **Svc-10-Help:** "Call Cleer" is hidden because there's no support number.

### 6 · Rider journey (8: 8 built)

- Rider-Job: a rider can now decline a job.
- Rider-Bank: the rider sees the account name before saving.
- RWA-Language, RWA-Job, RWA-Pickup, RWA-Door, RWA-Paid and RWA-Problem: the WhatsApp rider chat, in
  `shared/wa-bot/rider-chat.ts`. It is behind a flag.

### 7 · Cleer on WhatsApp (1: 1 partly)

- **WA-Chat-Seller:** alerts come with buttons while the seller's chat is open. Outside the 24-hour window they need
  approved templates.

### 8 · Account, trust and records (6: 5 built, 1 partly)

**Built:** Trust-Colours, Trust-Everywhere, Trust-Change (with "Ask for a review"), Edge-Language (read aloud and
bigger text) and Edge-Offline.

**Partly built:**
- **Alerts-Map:** pushes open the right screen. Several designed alerts have no backend event yet.

### 9 · Web, agents and staff (7: 0 built, 6 partly, 1 not built)

**Partly built:**
- **Agent-1 to Agent-5:** screens and rules only. The agent programme has no backend. Signed-in users see the
  people who joined with their invite code, and a note that the programme isn't open yet. Agent-3-Consent is the
  seller's own screen; nothing is ticked or sent for them.
- **Web-Find:** sorting is built. The match, delivery and total columns need the search to return them.

**Not built:** Web-Home, as explained at the top.

## Product decisions to confirm

- **Wording:** "held safely" everywhere the design says "Held by Cleer".
- **Underpaid transfers:** real buyers pay the full total and the short transfer is refunded. A top-up shows in
  preview only, because one deal is funded by one charge.
- **Payer name check:** a payer name that doesn't match holds the payout. The buyer answers "family", "my business"
  or "I don't know them". The seller never sees the payer's name.
- **Pay code guard:** it applies to new fixed-price goods links. The bands, limits, ₦250,000 photo line, review hours
  and the "second check" word list are the design's example figures, in `RULES.payCodes`. A code pauses after 3
  buyer reports.
- **Example figures for the risk and growth teams to set:**
  - Early payout caps: ₦500k, ₦1M or ₦2M by level.
  - Bring-your-customers rewards.
  - Agent access: 2 hours.
- **Fees:** the current flat fee stays. The design's simpler plan is kept as data
  (`CleerRules.simpleFeePlanProposal`).
- **Deposits by order kind:**
  - Cake, photo and rentals: 50%.
  - Make-up and entertainment: 30%.
  - Hair: 20%.
- **Starting early:** a trust score of 85 or more counts as "Excellent" and may start up to 7 days early.
- **Trust bands:** 80, 60 and 40.
- **Push titles stay "Cleer"**, so no amounts show on a lock screen.
- **No promises the backend can't keep** (times, call-backs, texts). These were reworded or left out.
