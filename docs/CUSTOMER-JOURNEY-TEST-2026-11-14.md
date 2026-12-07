# Customer journey test and data-usage pass — 14 November 2026

Driven in a real headless browser (390×844 phone viewport) against the testing backend, with two new test accounts created through the real email sign-up (codes read from the connected Gmail inbox): `james.akintola7+cleerqa1@gmail.com` (buyer) and `+cleerqa2` (seller), both on fictional UK numbers (+44 7700 900xxx, the range reserved for fiction). Test agreements: PADN-5GL9-J9JC (₦5,000, open), EFYB-WDSP-PQCJ (₦7,500, cancelled), ZQRN-V5XU-WZGY (₦3,000, open). No money moved; payments stay held on testing.

## Journeys exercised

| Journey | Result |
| --- | --- |
| Onboarding, guest "look around" | OK |
| Nigerian sign-up: short number, leading 0 | OK (Send code disabled; 0 stripped). SMS itself not exercised. |
| International email sign-up → code → password | OK. Code email arrived in ~20 s; weak password keeps Create disabled. Step counter jumps from "1 of 6" to "4 of 4" (cosmetic). |
| Login: wrong password, correct password | OK ("Incorrect username or password"). |
| Session after reload | OK in a normal browser. |
| Send funds: amount pad, phone, date (past dates disabled), description, fee options, create | OK after fixes below. |
| Seller opens link signed out → login → details → payout bank → accept | Fixed (details were hidden). Accept stays disabled until a bank is chosen. |
| Add bank: search, invalid/foreign account | Rejected correctly; fixed name leak below. |
| Buyer cancels before payment; seller reopens link | OK: "This link isn’t available". |
| Request payment / payment link without a bank | Asks for a bank on the same screen. |
| Ava support question | Fixed (see below). |

## Logic defects fixed

| Defect | Effect | Fix |
| --- | --- | --- |
| Seller's link screen kept the signed-out preview after login. | The seller was asked to accept with the amount and description hidden ("locked to a phone number"). | Preview reloads when the viewer signs in or switches account. Signed-out text no longer demands "that number" (forwarding is allowed). |
| Buyer timeline showed **"Funds Locked ✓ — Funds are securely held"** as soon as an offer was created. | Buyers were told unpaid money was protected. | Order is now Initiated → Accepted (seller accepts) → Funds Locked (payment confirmed). |
| "Agreement created" told a buyer to "share this link with the person paying". | Wrong person; the buyer is the payer. | Buyers are told to share it with the seller and that they pay once the seller accepts. |
| Fee card showed "Gateway fee ₦0" when the seller covers it. | Looked free; the seller loses the fee. | Shows "₦150 · paid by seller" or the split. |
| Seller saw "They choose when they accept" about their own bank. | Confusing. | "You choose below". |
| Bank lookup error displayed the account holder's full name ("okey Joy Chidimma") for any number typed. | Anyone could read the names behind account numbers. | The error no longer names the holder. Server: **30 bank-name lookups per account per day** (`RESOLVE_LIMIT`), previously unlimited. |
| Ava ended with a lookup on its last turn → treated as refusal. | "Let me connect you with our team" for a simple question and the chat moved to staff. | Last turn must answer in words (4 turns); Ava must answer before offering a screen button; refund/non-delivery knowledge matches more phrasings; empty replies are logged (`SUPPORT_AI_NO_TEXT`). |

## Data usage (measured)

| | Before | After |
| --- | --- | --- |
| First load (compressed) | ~7.0 MB | ~4.4 MB est. (icons −~1 MB br, images −1.4 MB, italics −0.13 MB) |
| Icon fonts (uncompressed) | 2,583 KB | 65 KB |
| Large images | 3.5 MB PNG | 0.2 MB WebP |
| Login + home requests | profile ×4, activity ×3 | ×2 each |
| 2 minutes idle on home | 40 API requests + 48 pings to outside sites, 36 KB | 4 API requests + 4 pings, 6 KB |

Changes:
- Icon references use the const style classes through `package:cleer_ui/icons/cleer_icons.dart`; the package barrel/widget kept every glyph. `scripts/trim-icon-fonts.py` (run by `deploy-testing.sh web`) subsets the fonts to used icons — Flutter's own shaker keeps ~90% because of ligatures. Two-tone layers come from `duotone_layers.dart` (`tool/gen_duotone.py`); a test fails if a new two-tone icon is missing.
- Large PNGs → WebP; unused italic font files removed.
- Periodic safety-net refresh: every 5–10 s → 60 s (live events still refresh at once). The first live connection no longer triggers a second full download. Bursts of live events are coalesced over 1 s in the customer app (150 ms in admin).
- Connectivity check: four outside hosts every 10 s → one HEAD request every 30 s.
- Bank list cached on the device for 7 days, trimmed, de-duplicated, popular Nigerian banks first.
- Hosting: app paths are served directly (previously every deep link such as `/a/CODE` took a 301 and a 404 before loading); the iOS app-links file rule is restored; images cached for a day, Rethink Sans for 30 days.
- Agreement creation: short-code check and server time run together. Creation still takes ~8 s over ~20 sequential requests; a single server-side "create and publish" call is the recommended next step.

## Not covered

Real SMS/WhatsApp delivery, card/transfer payment (held on testing), identity verification (mock provider), courier booking, accepting with a real bank account in the tester's name, disputes and payouts (need a funded agreement).

## Validation

Customer 155, admin 30, shared API 10, UI 1 Flutter tests; backend 141 shared tests and the proxy suite (5, including the new lookup budget); analyzers clean of errors and warnings.

## Testing deployment

- Backend: `testing` stack UPDATE_COMPLETE (live mode, payments still held). All 47 deploy-time settings read back identical; 167 handler tests pass after deploy.
- Customer web: hosting job 47 SUCCEED; live `main.dart.js` SHA-256 `5e34364b79c9bf876e8c56388c79baed600f3876573dfb73822447ad058c0b1c` matches the build.
- Hosting rules/headers applied to the hosting app (testing, testing-admin, old feature branch): `/home` and `/a/CODE` return 200 directly; `/.well-known/apple-app-site-association` returns 200 JSON (the known smoke failure); images send a 1-day cache header; testing-admin still loads.
- Measured live: first load 4,560 KB (was ~7,000 KB); login + home: profile ×2, activity ×2; 60 s idle: 7 API requests incl. agreement context, 2 connectivity pings, 7 KB.
- The admin app's code changed (icon import, refresh timing) but `testing-admin` was not redeployed. Production untouched.

## Follow-up: agreement creation and admin (14 November, evening)

**Defects fixed**
- Milestone agreements were published before their milestones were created. The server only accepts milestones on a draft, so they were refused and the failures ignored: milestone deals went out with **no milestones**. Options and milestones are now saved together while the agreement is a draft; any failure stops publishing.
- A failed publish was ignored and the app still showed "Agreement created" with a share link for a draft. It now reports the error.
- The invited account was notified when options were saved (still a draft). It is now notified when the agreement is published (`shared/agreement-invite.ts`, called from client-write).

**Speed:** the unused read-back after publishing is skipped (`readBack: false`) and draft setup runs in parallel. Live: 8.5 s / 23 requests → 6.5 s / 13 requests.

**Tests:** 3 new customer tests (`agreement_publish_order_test.dart`), 1 new backend test (invitation on publish). Customer 158, admin 30, shared API 10, UI 1, backend 141 shared + 168 handler — all pass.

**Testing deployment:** backend deployed (47 settings unchanged; client-write now carries `PUBLIC_WEB_BASE` = testing). Customer hosting job 48 (SHA-256 `e3cd1ef6…4ec4ec`) and admin `testing-admin` job 16 (SHA-256 `a87e6022…16af3`, icon fonts 3,000 KB → 12 KB) both SUCCEED and match their builds; admin sign-in renders without errors. Production untouched.

**Still open:** creation still makes ~6 sequential server calls; a single server-side create-and-publish would bring it to ~2 s but duplicates money-guard rules, so it was not done without review.

## Single-step agreement creation (approved by the user)

`clientWrite('createAgreement', { agreement, options, milestones })` replaces create → read-back → options → milestones → publish → read-back. It reuses the existing rules rather than copying them:

- `checkStatic('createAgreement')` and `checkStatic('createMilestone')` as for the separate calls.
- Publishing goes through `applyAgreementUpdate`, the same function the `updateAgreement` action now uses (transition rules, delivery role, funding verification, conditional move, invitee notice).
- Options use `agreementOptionsPatch`, shared with `setAgreementOptions`.

The server takes an explicit field list (`shared/agreement-create.ts`): the caller becomes initiator and buyer or seller by role, participants, status, timestamps and short code are set server-side, and server-only fields sent by the app are ignored. New guards: milestone amounts must equal the agreement amount and each milestone needs a date; a seller request must use the seller's own payout account. If a milestone fails the draft is not published. Empty index keys are omitted (DynamoDB refused `recipientId: null` on the first live attempt; found from logs, fixed, test added).

Live on testing: **2 requests, ~3.0 s warm / 3.5 s cold** (was 8.5 s / 23 requests). Seller link and buyer timeline verified on the new agreement V4YB-7F8T-QHRL.

Tests: 4 backend (`agreement-create.test.ts`), 2 customer (`agreement_publish_order_test.dart`). All suites pass (backend 141 + 172, customer 157, admin 30). Backend deployed with all 47 settings unchanged; customer hosting job 49 matches its build. The direct `createAgreement` mutation remains for older app versions.

## "Draft with Ava" (14 November, night)

**Symptom:** every draft failed. The server returned `INVALID_PROMPT|Use up to 2,000 characters.` for any prompt.

**Causes and fixes**
1. The Ava Lambda serves both chat and drafting. It detected drafting with `event.info.fieldName`, but Amplify passes `event.fieldName` (every other handler uses it). Draft requests fell into the chat path, found no chat message and failed. The test used the same wrong event shape, so it passed. Fixed, and the test now uses Amplify's real shape.
2. Once requests reached the model, replies were often discarded: the model wraps its JSON in a code block and adds a sentence after it, and the parser only stripped a fence at the very start and end. `extractJson` now takes the object wherever it is. The staff dispute assistant had the same parser and is fixed too.
3. Customer drafts were also rejected for an invented source reference or for running slightly over 500 characters. Invented references are now dropped (staff answers stay strict) and long drafts are trimmed to whole sentences.
4. Quality: the app now sends the details already entered (role, amount, category, date, milestones), so drafts use the real price. The policy context labels the buyer-silence rule as milestone-only and the 2% as the provider's gateway fee; before, drafts claimed one-time deals release after 72 hours of silence and called the gateway fee a Cleer fee.

**Live result:** a draft for "Used iPhone 12 … Lekki within 3 days" returns in about 5 s with the price NGN 15,000, 24-hour inspection after proof of delivery, and release on buyer confirmation or when the window closes. The draft is shown for review with "Use this draft".

Tests: backend 146 shared + 172 handler; customer 157. The backend was deployed several times while fixing (all 47 settings unchanged); customer hosting job 50. The other session's cost-control code, already deployed by it at about 20:55, was included unchanged.

## "Draft with Ava" improves the customer's own description (14 November, late)

Requested behaviour: the draft must be specific to the transaction, start from the customer's own description, make it standard and unambiguous, and offer versions to choose from.

- **Server (`shared/ava-agents.ts`, AGREEMENT agent):** rewrites the customer's words for this deal, using the app's deal details (role, amount, category, date, milestones). Keeps every fact, adds none: no claims the customer didn't make (works, genuine, new, unlocked, warranty), no invented specs, prices or dates, no hedging. Unknowns are marked `[to confirm: …]`. Cleer fees and release rules are left to the app. Returns up to three `options`: Clear and short, Detailed and Checklist, each at most 500 characters (trimmed at a sentence or line), plus up to five questions to settle. `draft` equals the first option for older apps. Seller listings keep a single draft.
- **App (`ava_draft_sheet.dart`):** the box is prefilled with the customer's description ("Your description: Ava will make it clearer"; a hint appears if it is empty). "Suggest clearer versions" shows the options as selectable cards (first selected), then "Worth confirming with the other party". After the review tick, "Use this description" puts the chosen version into the description field.
- **Live check (testing):** from "iphone 12 blue 128gb, battery 85, small scratch on back, charger included" on a NGN 15,000 deal, the three versions kept every fact and the price and asked about network lock, other damage and accessories. Choosing "Detailed" filled the description (430/500). One run's Detailed version added "fully functional", which led to the stricter no-new-claims rule; three local runs with that rule added no claims.

Tests: backend shared 147 (new options test), handler 172; customer 158 (new choice test).

**Deployment:** backend with the options deployed at 23:05; the stricter no-new-claims rule deployed at 23:33 after Codex finished (47 settings unchanged both times); customer hosting job 51 matches its build. Three live runs after the final deploy added no claims and applied the chosen version. Unknowns such as unlock status, screen condition and IMEI appear as `[to confirm: …]`.

Earlier note: The final deploy collided with a concurrent `npm ci` started by the Codex VS Code extension in the same folder, and `node_modules` is currently being reinstalled by that process. Redeploy the backend once it finishes: `./scripts/deploy-testing.sh backend`, with settings pinned as usual.
