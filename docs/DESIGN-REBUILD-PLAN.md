# Design rebuild plan

The design is the canvas “Cleer app flows” (291 screens, nine journey pages). This file tracks how the code is brought in line with it, one journey at a time. Each phase is a pull request that must pass CI.

## How the status column was worked out

`scripts/design-audit.py` reads every board's sentences and looks for them in the product: the app strings, the Dart source and the server's messages. Sample data (names, amounts, dates) is set aside. It also finds which folder of code uses those sentences, which shows that a page was built for the board.

- **In code**: at least 90% of the board's sentences exist, and at least half are used from one folder.
- **New**: under 40% exist, or under 70% with no folder using a quarter of the board, and no code names the board.
- **Partly in code**: everything between. Either a page exists with wording missing or different, or the wording exists but spread over other pages.

A status recorded by a person is never lowered by the script; it can only be raised. What the script cannot see is layout, spacing, colour and behaviour: those are checked when a page is rebuilt to its board, and the entries under Done say which pages have been. A board made of sample messages (a chat, a set of texts) measures low even when the feature exists. The sentences each board is missing are listed in `docs/DESIGN-AUDIT.md`. To run it again: `python3 scripts/design-audit.py <folder of the design's boards> --write`.

By that count: 175 screens are in code, 104 partly, 12 new.

## Phases

1. **Screens the code already has**: getting started, the core buyer deal, account. Bring layout, wording and navigation in line.
2. **Seller and business tools.**
3. **New features**, one at a time, each with backend, sample data and tests: deposits, Pay via Cleer and its checks, rider flows, the abroad flow, service providers, agents, fee and level plans.

## Tailor job in stages (Svc-7) · finished 10 Dec 2026

The screen (StagedJobScreen: style, measurements, three stages split by `tailorStagePercents`, asking for each stage) was already built. What was missing was the promise under the ready date: "We remind you 3 days before, and tell Ngozi if you're late". The `jobReminders` sweep (shared/job-reminders.ts) now reminds the seller once, `jobReminderDaysBefore` (3) days before the ready date. Once the ready date has passed in Lagos and the last stage hasn't been asked for, it tells the customer (the rest of the money stays held) and the seller once. Not built: the board's photos of the style and her fabric. A deal doesn't store pictures for the terms yet, so the style is a line of text.

## Released at the door (Cash-2-Door) · built 10 Dec 2026

Not cash: the board is the seller's view after the buyer checks the item at a rider or meetup handover and gives the code. Owner decision, 10 Dec 2026: built with Cleer's existing release rule, not the board's "payout started at once". Every release waits `RULES.release.coolOffMs` (2 hours) before the payout is sent, and the buyer can report a problem until `reportCutoffMs` (10 minutes) before then, so a report never comes after the money has left. The card (DoorReleaseCard, on the seller's deal page) says: code accepted at 9:53; the amount is held for the 2-hour check, then sent at 11:53; until 11:43 the buyer can still report a problem; what the buyer sees; View receipt. Once paid: "on its way to your bank". The board's bank name and last four digits are left out: the deal page doesn't hold the payout account.

## The full price before you pay, from abroad (Abroad-4-Total) · built 10 Dec 2026

AbroadTotalScreen opens from the buyer's card ("See the full price") on a parcel going abroad, once the seller has priced the carrier. Every figure comes from the deal's own breakdown and the rules, so the page and the pay step agree: the item, the carrier price, the payment fee, the extra for a card from outside Nigeria (`internationalCardRate` minus the normal fee, as the pay step charges), the total, and the total with a Nigerian card or a transfer. Then the duty note, the expected time (the carrier's estimate, else `internationalDeliveryDays`), the 72 hours to check it, Pay, and "Ask about the shipping price".

Differences from the board: Cleer's service fee is 0 (`cleerServiceRate`), so the 2% is called the payment fee; the foreign card line uses the configured rate; "View the DHL quote" and "Seller sends it by" are left out (no quote file or send-by date is stored).

## Deposit · customer didn't come (Dep-7) · built 10 Dec 2026

- *When*: a paid deposit order whose collection time (Lagos) is `collectionLateAfterMs` (2 hours) past, and the balance not yet asked for. Without a collection time nobody is chased.
- *Cleer messages the customer* (shared/deposit-no-show.ts, the `depositNoShows` sweep): up to `noShowNudges` (3) times, `noShowNudgeEveryMs` (1 hour) apart, through their usual notifications. The seller is told once. The board says "We called and texted her"; Cleer has no voice calls for this, so the page says "We messaged {name} 3 times · No answer since 12:05 PM".
- *Open until* `collectionHoldUntilHour` (6 PM) that day, or the next day when the customer was only late after 6 PM.
- *Closing*: after that time the seller can close the order, and the sweep closes it itself if the customer never answered in the chat. It is a cancellation with the new reason `CUSTOMER_NO_SHOW`: process-refund only returns what is still held on a milestone deal, so the seller keeps the deposit already paid to them and the customer gets the balance back, less the payment fee. Both are told.
- *Fails closed*: nothing closes while the deposit hasn't reached the seller (staff get one case), the balance was asked for, or there is a dispute, a hold or a cancel request. A customer who answered keeps the order open until the seller decides.
- *Board differences*: "pays the balance" on the board; on Cleer the customer paid in full up front, so the page says the balance is released when they confirm.

## Shop team (Biz-Staff, Staff-Invite) · built 10 Dec 2026

Owner decisions, 9 Dec 2026: payouts and bank details are owner only (the invite board's bank switch is left out); the board's two roles, Manager and Packer, replace Products and Shipping; a Manager may accept orders and reply to buyers.

- *Roles* (shared/store-staff.ts): stored as before, so no data moves. LISTINGS is a Manager: products, questions, the shop's orders (accept, send) and the buyer chat. SHIPPING is a Packer: the shop's paid orders, to mark them as sent. Both send orders from the shop and from the owner's payment links. Nobody but the owner sees payouts or bank details, releases or refunds money, or changes the shop.
- *Invite* (StaffInviteScreen): name, phone and the two switches. Orders on makes a Manager; marking items as sent alone makes a Packer. The name must be the first or last name on the Cleer account at that number, so a mistyped number never gives a stranger the shop (only yes or no; the account's name is not shown). Up to `RULES.shopTeam.maxStaff` (5).
- *Accept*: a Manager accepts an order through the app's own acceptAsSeller, run as the owner. Never one that still needs the owner's bank (a pending payout account, or a deal paid to a named account). The owner gets an activity saying who accepted.
- *Chat*: a Manager reads the deal chat (numbers and emails hidden) and replies as the shop. The message is the owner's, so it reads as the shop's on both sides, and starts with "Kemi (Tunde Gadgets team):". The usual chat scan checks it. `RULES.shopTeam.chatPerHour` messages an hour; closed once the order is finished.
- *Remove*: access ends on the next request; what they did stays.

## Next: pay from a code or link without an account (PayBtn-5, 6, 7)

Owner's choice, 9 Dec 2026: **phone-verified guest**. No account or password; the buyer confirms their number with a
one-time code, then pays. It touches sign-in and payments, so it is built in steps, each its own pull request:

1. **Done (off)**: *Guest risk checks* (shared/guest-risk.ts), before any code is texted: Nigerian numbers only for
   now; refused when the number has any scam report or a frozen, suspended or closed account; refused when the SIM
   changed in the last 7 days or the SIM-swap check can't be made (provider set by SIM_SWAP_URL / SIM_SWAP_KEY; until
   then every guest code is refused). Limits (RULES.guestPay, enforced in step 2), inside CBN Tier 1: ₦30,000 a deal,
   ₦30,000 a day, ₦100,000 a month, 3 deals a day.
1. **Done (off)**: *CBN Tier 1 for guests* (shared/guest-identity.ts): after the code the guest gives their BVN, checked
   automatically (Dojah BVN lookup). It must be registered to the same number the code went to, the holder 18 or
   over, not on a Cleer account (they sign in instead), and one BVN serves one guest number. 3 lookups a number a day.
   Only a keyed fingerprint of the BVN is kept. A session can't pay until this passes.
   *For counsel before switching on*: whether holding a guest's money needs Cleer's own licence or a licensed partner,
   and whether guests are Cleer's customers under the KYC tiers (built as if they are).
1. **Done (off)**: *Server, guest session* (shared/guest-session.ts; public `guestCodeStart` / `guestCodeCheck`; switched on with GUEST_CHECKOUT_ENABLED): "send code" and "check code" for a phone number (the same limits as the deal-link code: 10
   minutes, 5 tries, 3 sends an hour); a short-lived signed guest session for that number. A guest is a buyer record
   keyed by the number, with the phone-level (₦50,000) limit, so fraud and limit checks stay as they are.
2. **Done (off)**: *Server, guest deal and payment* (shared/guest-deal.ts; public `guestCreateDeal` / `guestCheckout`, which need a session past the BVN check). Fixed-price links only; the limits are counted atomically when a payment starts (a deal once, however many retries); the seller's own number can't pay their link; guest deals get no fee-free offer and never count toward rewards; the guest record carries a marker, not the number, so nothing that looks people up by number finds it. Still to add with the screens: a courier price for a guest (today a guest collects, or uses a price token minted for them). Was: make the deal from the link with the address and delivery choice (PayBtn-6), and
   start the hosted payment through the same payment guard as a signed-in buyer.
3. **Done (off)**: *Texts* (shared/guest-texts.ts, guest-track.ts): every update on a guest's deal goes by text to the number on the deal, once each, with their own tracking link (a key tied to that deal and number) and "Cleer never asks for your code. Not you? Open the link." No code, address, bank or amount is ever in a text: the delivery code is on the tracking page. "This wasn't me": unpaid, its time to pay ends at once and the usual sweep cancels it; paid, the payout is held and staff get a high case to refund only to where the money came from; the guest number is frozen either way. Was: the tracking link and the delivery code by text after payment, and every update after.
4. **Done (off, CleerRules.guestPayOn)**: *App*: "Pay without an account" on a fixed-price link's checkout when signed out → PayBtn-6 (number and address with landmark and state, collect it, item + Cleer fee = You pay, held-money note, the day's limit) → the texted code → the BVN → Flutterwave's page → PayBtn-7 (what happens now, "We texted 0803 ••• 4567", Track my order, Create my account). The order page at /o/<code>?k=<key> (the link in the texts) shows where it is and has "This wasn't me". The session is kept in memory only. Then (guest-claim): a rider price for guests after the BVN check, asked of the delivery service as the guest's own buyer record, so the price is bound to them, the link and the address (shared/guest-quote.ts); "Create my account" with that confirmed number moves the guest's deals to the account and closes the guest record (a frozen guest moves nothing); PayBtn-5 "Or send the code to Cleer on WhatsApp · We reply with the same page": the assistant answers an open pay code with the seller's page on Cleer's own site (20 a number an hour), and the row shows only while Cleer answers on WhatsApp. Was: PayBtn-6 checkout (number, address and landmark, rider or collect, Cleer fee, "Pay ₦47,900"), PayBtn-7 "Paid"
   page (what happens now, "We texted 0803 ••• 4567", "Track my order", "Create my account" which claims the deals made
   with that number), and PayBtn-5's "Send the code to Cleer on WhatsApp".

## Rules for every phase

- **Nigeria is high risk (owner, 9 Dec 2026).** Everything is built as if it will be attacked: checks fail closed (when
  a check can't be made, the risky step is refused, not allowed), limits are low until someone is verified, money only
  goes back where it came from, and every new money or identity path gets its own abuse tests.

- No figure is typed into a screen. Amounts, counts, limits and fees come from providers or the backend; prices and limits still to be decided come from config with a placeholder.
- Preview mode (`SampleData`) must show every new element, so each screen can be checked without an account.
- Wording follows the code where the code has a rule. The design says “Held by Cleer” in places; the code's rule since December is “held safely”, because the money is held through Flutterwave. The code wins until compliance says otherwise.
- Every change ships with tests in `apps/cleer_user/test`.

## Done

- **Seller journey, first pass**:
  - *Storefront*: the About tab lists the seller's tools with what each is for (Where buyers find your shop · Area, distance and pickup; Questions on your listings · Answer once, every buyer sees it; Tell my customers · One message, they pay safely; Pay via Cleer button · For your website, pictures and videos; Seller badge · Show your trust score anywhere; Wanted near you · Buyers asking for what you sell; Business tools). Reviews: "Only buyers who finished a deal with you can leave a rating."
  - *Store-Wanted*: "Wanted near you", the board's intro, "Ikeja · asked 12 min ago", "Up to ₦90,000", "I have it · send a price", "Not mine" (hidden on this phone), and "Buyers see your price, distance and trust score, not your phone number." "Ikeja · within 10 km · asked 12 min ago": the buyer's Find location goes with the post, rounded to about 1 km, and the seller sees only the distance band (1, 2, 5, 10, 20 or 50 km), never the point.
  - *Trust-Share*: "Scan to check me and pay", "Story sticker", "Post to my WhatsApp status · Goes out as a picture with the link", and "Your score on the badge updates by itself. If it drops, the badge changes colour too." Built to the board's list: the story and shop sticker previews side by side, then one card with "Add the link to my Instagram bio" (→ "Bio text copied"), "Post to my WhatsApp status" (shares the story sticker as a picture with the link → "Posted to your status"), "Put a “Pay via Cleer” button on my website · Copy embed code" and "Print stickers for my shop and packaging · With my QR code", and the live-score note. Each way carries its own `from=` tag on the shop link.
  - *Bring-3-Message*: the shop card reads "Trust 88 · Excellent · Pay safely with Cleer", with the band's word.
  - *Bring-2-Tell*: the message names the owner ("Hello! It’s Bimbo from Bimbo’s Bakes…") when their ID name is known, "All selected", and "Cleer never messages your contacts itself…". Kept: "held safely until you get what you paid for" (the board's "until you collect your cake" is one seller's own words). The board's layout: the message in a WhatsApp bubble with "Edit" and "In Yorùbá" (the message in Yorùbá, Pidgin, Hausa or Igbo, written for the app's languages: a native speaker should read them before launch), "Customers · Select all", rows with initials and a tick box. "Add from my contacts" opens the phone's own picker (no contacts permission; only the person picked is shared with the app): they show as "In your contacts", Cleer is sent the first name only, and the number stays on the phone, where it opens that person's own WhatsApp chat (a number starting 0 is read for the phone's country, so sellers abroad work too).
- **No more hand steps for returns and working days (owner, 9 Dec 2026)**:
  - *Return booked by Cleer* (shared/return-shipping.ts): "Book the return" prices a courier from the buyer's address back to the seller's pickup address (the courier that delivered it, when it quotes). Buyer pays (they asked to cancel): booked at once, the price recorded as a "Return to sender" charge on their refund, never more than that refund. Seller pays (wrong or faulty): they're asked to pay the price plus a 10% margin (unused part back to them); once paid it is booked by the courier sweep within 15 minutes, or at once if either taps again. Not paid in 48 hours: the payout sweep lets the buyer keep the item and refunds them.
  - *The courier's delivery scan* of the return at the seller refunds the buyer from the held money; the deal's own delivery is untouched. A failed return opens a staff case.
  - *Working days* skip Nigerian public holidays: fixed dates, Good Friday and Easter Monday worked out, and the Islamic holidays at their published estimates (ng-holidays.ts; change a date there when the Government declares a different day). A holiday on a weekend is taken on the next working day.
  - The return's details live in one JSON field on the dispute (`returnInfo`) beside `returnState`: more single fields pushed the schema's types past what TypeScript can check. A seller's return payment is told apart by its `RETPAY-` code.
  - *Courier insurance payout* (shared/insurance-payout.ts): on a deal cancelled because the courier lost the parcel, staff record what the courier's insurance paid and the courier's settlement reference (Transactions → the deal → "Pay the seller the courier’s insurance"). A second admin approves; never more than the item's value; once per deal; the bank's transfer charge comes off as on every payout. It is filed under its own INSURANCE ledger, so the deal's own money check is untouched, and the next payout sweep sends it, with the row id as the bank's idempotency key.
- **Pricing proposals, built switched off (owner, 9 Dec 2026)**: turn on in `RULES.proposals` (shared/rules.ts) and `CleerRules` together; a test checks the two match.
  - *Fee-2-Checkout* "Free · deal 3 of your first 5": a buyer's first 5 deals carry no Cleer fee, up to ₦5,000 of fee a deal. Decided when the payment starts by claiming one of the buyer's numbered free slots (so two payments at once can't both take the last one, and a slot from a deal never paid and since cancelled is reused); the waiver rides on `feeWaived`, which payouts, refunds and receipts already honour. Checkout shows the line and charges the matching total. Off: exactly as before.
  - *Back-5-Level*: Silver at 10 deals, Gold at 40 deals and Trust 80+, Platinum at 150 and Trust 90+; perks "Fee back on 1 deal a month", "Early payout · lower fee", "Same-day payout"; what counts (no dispute lost, buying and selling both, not under ₦2,000, not more than 3 a year with the same person). The Levels page shows this board when on. The perk money (fee back, lower fee, same-day payout) has its rules and tests (`monthlyFeeBack`) but is not yet wired into payouts: that waits for the owner to pick the numbers.
- **Owner decisions, 9 Dec 2026**:
  - *Fee*: the Cleer fee is 2% of everything the buyer pays, delivery included. The Nearby board now shows ₦1,690 and ₦86,190.
  - *Report and block*: a person can block someone from a deal chat (with a report to staff), see and unblock them under Profile → Blocked people. While either has blocked the other: no new deal (shop, payment link, deal link), and chat messages between them are removed as they arrive. Paid deals carry on.
  - *Complaint* (Nigerian practice: CBN wants a tracking number at once and resolution within two weeks; fintechs reply within a day): the number goes by text and email straight away, whatever the notification choices; a person replies within 1 working day; resolved within 14 days; past that, or if they disagree, we tell them how to take it to the FCCPC or the CBN. Staff cases carry the reply-by and resolve-by times.
  - *Lost parcel*: no scan for 48 hours, Cleer chases; the courier then has 72 hours. Still nothing: staff declare it lost (high case), the buyer is refunded from the held money (the payment fee is kept, as on every refund; the delivery fee comes back if the courier refunds it), and Cleer claims the item's value from the courier's cover for the seller. Cleer pays neither. New refund reason "Parcel lost by the courier".
  - *Returns*: the seller pays the return courier for a wrong or faulty item, before it is booked; if not paid within 48 hours the buyer keeps the item and is refunded. The buyer pays when they asked to cancel (from their refund). The buyer can "Book the return" or tell the seller "Adaeze said I can keep it"; the seller can confirm "It's back with me" or "Let Tunde keep it", and the refund goes out.
  - *Held safely* stays the wording. *Nearby-Service* keeps "held until the work is done".
- **Notifications and the public seller page**:
  - *Back-4-Notifications*: "Your rider is 5 minutes away. Have your delivery code ready. Check the item before you share it." is sent once per delivery, when the rider's shared location after pickup is within the distance covered in `riderNearMinutes` (5) at `riderCitySpeedKmh` (20), and not yet at the door. The payout notice says what the money was for: "₦22,500 sent to your bank account for Cake deposit." The rules (what happened, the amount, what next; no "we miss you"; no hidden amount) were already in notification-copy.ts. Not built: the fitting reminder and "2 more deals to Gold" (no scheduled reminders for appointments; the level nudge waits for the Back-5 decision).
  - *Trust-Public*: the seller page shows "Bank in Bimbo's name" when the account payouts go to carries the seller's verified name (only yes or no is shared), "Business registered", "Orders done", "Reviews come only from people who paid Bimbo through Cleer.", "Pay Bimbo safely", and "Report this page" (anyone can report; one case for staff per page, person and reason; nothing changes on the page until staff have looked).
- **Buyer journey: tracking, failed delivery and the card page**:
  - *Del-2-Track*: for a booked courier the code card says "Give it to the courier only after you have checked the item."; while it travels, "Your money stays held safely until you confirm, or until your check time ends with no problem reported." *Path-Abroad*: "…until you confirm the parcel arrived."
  - *Path-Bus*: the bus company and parks ("ABC Transport · Jibowu → Utako Park") and "Show it at the parcel desk with your ID."
  - *Path-Failed*: where the money is, "Chat with Adaeze", and the deal's own cancel options (Ask to cancel where it applies).
  - *Pay-Card-Page*: Cleer's page before and around the payment company's: "Secure payment page · Run by Flutterwave", "Card details are entered on the payment company's page, not in Cleer.", and "Cancel and go back". The card form itself is the payment company's.
  - Kept as the app says it, by the existing rule: "held safely" where boards say "held by Cleer"; the share message, which does not say "Cleer holds the money". Not built: the shared link's preview card (WA-Share), which needs the link to be served with a preview.
  - Complaint is unchanged and asked as a decision: the board promises the number "by text and email" and "a person replies within 2 working days"; the app gives the number on screen and in activity and promises no reply time.
- **Buyer journey: scam protection in the deal chat** (Scam-Fake-Staff, Scam-Off-Platform):
  - When the chat scanner catches someone saying they are Cleer, or asking to be paid outside Cleer, the other person sees the board's card: "This is not Cleer" (report, or keep the money held) or "Paying outside Cleer isn't protected" (report the seller, or pay through Cleer). The person who sent the message is offered nothing (`aboutUserId` on the warning).
  - *Report* (`shared/chat-report.ts`, account-action `reportChat`): a case for staff (`USER_REPORT`) with the deal and the reason, once per deal, person and reason. It moves no money.
  - *Numbers hidden*: phone numbers and 10-digit account numbers in the other person's messages are hidden ("[number hidden]"), so the board's "We also remove phone numbers and account details from deal chats" is true on screen. The message is stored as sent, so staff can still read it.
  - "Report and block" on the board is "Report to Cleer" here: there is no way to block someone yet, and blocking the other person on a deal with money held would stop them sorting it out. Asked as a decision.
  - Tests: `amplify/tests/chat-report.test.ts`, `apps/cleer_user/test/buy_scam_guards_test.dart`.
- **Buyer journey: what a result costs** (Nearby, Nearby-Service, Back-2-Reorder):
  - *The shop's own rider* (`shared/listing-terms.ts`, `storefront-action`): a seller sets a rider fee (₦0 to ₦5,000, `RULES.orders.listingOwnDeliveryFeeMax`) and a day (today to a week) on a listing sent by rider. Find shows "Delivery · rider, today ₦2,500", "Delivers today", "Lowest total" and "Totals include delivery and fee". At checkout the buyer chooses the shop's rider, a courier, or to arrange it; the rider fee is added, held, and the seller's only once the item reaches the buyer (the same rule as a seller's own rider chosen on a deal, `deliveryFeeState` SELLER_SHIPS), and back to the buyer otherwise.
  - *A service's terms*: call-out fee (added to the job and held with it, named on the deal), "parts included" or "labour only", and fixed or priced after a look. A job priced after a look shows "From ₦15,000 · estimate · Price not fixed · quote after a look", and is never bought at its estimate: the buyer asks for a quote.
  - *The payment fee* is worked out as at checkout: on everything the buyer pays, delivery and call-out included. The boards' examples show it on the item only (₦1,640 on ₦82,000); the app shows ₦1,690 on ₦84,500, because the payment company charges on all of it.
  - *Order again* shows the same rider fee and call-out.
  - Tests: `amplify/tests/listing-terms.test.ts`, `amplify/functions/shared/nearby-storefronts.test.ts`, `apps/cleer_user/test/buy2_find_test.dart`, `apps/cleer_user/test/shop_terms_test.dart`.
- **Buyer journey, third pass: buyer hasn't confirmed** (seller's view):
  - *Edge-Del-Silent* (`delivery/widgets/delivery_edge_screens.dart`, `SilentBuyerCard`, on the seller's deal page): after delivery, while the buyer has said nothing, the seller is told not to chase them, sees a countdown to when the money is paid on its own, and what the buyer is told. The board's proof line and "we remind them twice" are left out: the card does not know either.
  - *Edge-Del-Late made true* (by decision, a money rule): an automatic release now waits 2 hours before the payout, as the buyer's own release always did (`evaluate-deadlines/auto-release.ts`, `RULES.release.coolOffMs`). In that pause the buyer can report a problem, which holds the money like any report (`shared/release-pause.ts`, `dispute-action`), until 10 minutes before the payout is due (`RULES.release.reportCutoffMs`, so a report can never race the payout). The payout run reads the deal again just before paying. Not for deals paid in stages. The late-report screen opens the report itself and says until when; the deal page offers "Report a problem" during any release pause. Every seller's payout after an automatic release now arrives 2 hours later.
  - Tests: `test/buy_delivery_edges_test.dart`.
- **Buyer journey, second pass: accept, locked link, link guard, over-limit board** (design with Edge-Limit-Mid corrected):
  - *Accept deal and the locked link* (`agreements/accept_agreement/widgets/steps/agreement_details_step.dart`): about 30 sentences typed into the page now come from the app's strings. A number-locked link says, as the board does, "This link is locked to the phone number ending 0142. Only that phone can open the deal."
  - *Suspicious link in chat* (`chat/widgets/chat_link_guard.dart`): a link to a page dressed up as Cleer gets the board's words ("It looks like a Cleer page but isn't…", "Looks like cleer-payments.com.ng"). Any other outside link is still hidden, and is only said to go elsewhere. It names cleerpayments.com only, as the board does (by decision, the only address named or accepted as Cleer's).
  - *Edge-Limit-Mid board corrected* (by decision): "Accept and wait" and "Accept anyway" are gone, because the limit counts every deal ever done and part-paying a deal is not built. The board now shows the two options that work.
  - Not added: "Remind the buyer to pay" on the fake-alert card (the deal page already has Send reminder, limited to one every 12 hours); "Report this person" and "Report a fake alert" wait for a way to report someone.
  - Tests: `test/buy_scam_guards_test.dart`, `test/find_product_deal_test.dart`.
- **Buyer journey, first pass: finding** (design `1796774586-7217`, with Nearby-Service corrected):
  - *Find a product or service* (`storefront/widgets/nearby_storefronts_screen.dart`): title, the in-stock and provider lines, the shop count, "From Google · prices not shown" and the warning read as the boards do; the shop button is "Pay via Cleer", as the warning names it. The result line reads "About 2 km away · 14 deals · ★ 4.9". About 50 sentences that were typed into the page now come from the app's strings, most from strings that already had Hausa, Igbo and Yorùbá.
  - *Find-Edit, Find-Edit-Service* (`storefront/find/find_edit_screen.dart`): "Type it or say it", with a mic in the first field that fills the form from what the assistant understood. Nothing is searched until Show results.
  - *Nearby-Service board corrected*: it said "Pay when the work is done", "Pay after the work" and "you only pay when the work is done". The buyer pays first and the money is held, so the board now says what the app says: held until the work is done.
  - Not built, because the product has no such data yet: exact and close match labels, a delivery price and day on each result ("Delivers today", "Totals include delivery and fee", "Lowest total"), a service's call-out fee, parts included, "price not fixed" and "quote after a look", and where the job is done ("At my home"). Trust-Public (the seller page without login) is not built.
  - Five sentences elsewhere in the journey were aligned with their boards (return, decided dispute, fake alert, reminders).
  - Tests: `test/buy2_find_test.dart`, `test/nearby_storefronts_screen_test.dart`.
- **Audit of every board against the code** (design `1796771164-db76`): the status table below had fallen behind the code. It was first worked out from app strings alone and only updated for boards rebuilt since, so many boards built in between still read "New". `scripts/design-audit.py` now measures each board (see "How the status column was worked out") and rewrites the table; `docs/DESIGN-AUDIT.md` lists, board by board, the sentences the product does not have. No status was lowered. Splash-Failed was on the canvas but missing from the table and has been added.
- **Getting started: the account lock** (design `1796771164-db76`), built and switched off (`TAKEOVER_LOCK_ENABLED`, default `false`):
  - *What sets it off* (`amplify/functions/shared/takeover-lock.ts`): a payout bank change asked for from a device that first signed in within 24 hours (`RULES.security.newDeviceWindowMs`), on an account that already has an older device. The change is refused, the account is locked, releases are refused (`client-write` `releaseFunds`) and payouts are held. The device is read from the sign-in token, never from what the app sends. An account's first device never locks it.
  - *Edge-ID-Takeover* (`lib/ui/security/takeover/takeover_screens.dart`): opens over Home when the account is locked, and when a bank change is refused (`add_bank_account_bottom_sheet.dart`). By decision no place is shown, and the board was changed.
  - *It was me*: on a device the account has used for longer than the window, the password lifts the lock. On the device that set it off the password is not enough: the person enters the NIN or BVN the account is verified with and takes a selfie (`verifyIdentity` with `purpose: 'UNLOCK'`), three tries a day.
  - *It wasn't me: secure my account*: only on a device the account has long used. A new password is set (same rules as everywhere else), the new device is forgotten, every device is signed out, and the lock lifts.
  - *The alert* (Alerts-Map, 10 Dec 2026): when the lock is set, the owner gets "We locked your account to keep it safe" in the app (a push to every signed-in phone) and by text to the account's own number. It names the phone and opens the lock pages from activity. A failed message never undoes the lock. The three follow-on pages (password, new password, selfie proof) have no boards of their own.
  - Limit: the bank itself is saved by the app straight to the database, so an altered app could skip the question; that bank then only meets the existing 24-hour wait. The abroad bank check is unchanged: it only accepts a bank in the person's own verified name.
  - Not yet run against a live sign-in pool. Rehearse on the testing deploy before switching on: it depends on the sign-in token carrying `device_key`.
  - Tests: `amplify/tests/takeover-lock.test.ts`, `apps/cleer_user/test/page1_lock_test.dart`.
- **Getting started: Signed-in devices and "Is this your phone?"** (design `1796770260-c33b`):
  - *Signed-in devices* (`lib/ui/profile/account_security/widgets/signed_in_devices_screen.dart`): rebuilt to the board. Each other device can be signed out, or all others at once; this phone is marked. By decision no place is shown: the app does not know one, and the board was changed. Signing a device out stops its sign-in being renewed, so it stops working within the hour, and the note says so.
  - *Is this your phone?* (`new_device_screen.dart`, same folder): shown once after signing in on a device the account has not been confirmed on, when the account has been used on another device before. The first device an account is ever used on is confirmed without asking. Until the person confirms, paying and changing a bank on that phone ask for the password (`AskBeforeMoney.holdForNewDevice`); the person's own shared-phone switch is not touched. "This isn't me" signs that phone out and forgets it.
  - The existing sign-up step with the same class name (`SecureDeviceScreen`, fingerprint choice) is a different page and is unchanged.
  - Tests: `test/page1_devices_test.dart`, `test/gap_behaviors_test.dart`.

- **Getting started: invite landing, phone country, bank check, ID already in use** (design `1796769734-19ac`):
  - *Invite landing* (`lib/ui/referrals/widgets/referral_landing_screen.dart`): an invite link (`/r/CODE`) now opens a page that says who invited you, how Cleer works, and offers "Create a free account" or "I already have an account". It used to jump straight to sign-up. The inviter is read by the public lookup `referrer` (`amplify/functions/shared/referral-landing.ts`): first name and last initial, trust score, completed deals, nothing else. A code nobody holds, or a frozen or closed account, names nobody. Someone already signed in goes Home.
  - *Phone country* (`lib/ui/common/pickers.dart`): the sheet is rebuilt to the board. Nigeria first where it is offered (log in, forgot password), then the countries people abroad most often sign up from, then every country. The country in use is ticked. The board's order was changed to the real one.
  - *Bank check* (`lib/ui/auth/abroad/bank_check_screen.dart`): rebuilt to the board at the rule's ₦50 (the board said ₦100; by decision the board was changed). The page no longer asks which bank you will send from: the server reads that from the transfer. The narration is on the page and on the board, because it is how the transfer is found. "Use another way" opens Cleer Support.
  - *ID already on another account* (in `lib/ui/kyc/widgets/verify_identity_screen.dart`): the board's page, for NIN or BVN, with "This is my NIN, help me" and "Use my BVN instead". The note says what happens today (a person at Cleer Support checks both accounts and can freeze the other one), not that the other account is locked by itself.
  - Tests: `test/page1_signup_test.dart`, `amplify/functions/shared/referral-landing.test.ts`.

- **First deal: the step-by-step guide, "First deal done", and Home for returning users** (design `1796766848-cad0`):
  - *The guide* (`lib/ui/first_deal/first_deal_guide_screen.dart`): the five steps, "You are here", who holds the money, and Cleer Support. Opened from one row on the deal page that shows only on someone's first deal (the oldest open deal of someone who has finished none; `lib/domain/policies/first_deal.dart`). The row is on the Pay-4-Deal board. By decision there is no named person and no reply time: the card says "Cleer Support is here for this deal" and opens the support chat. There is no video, so "How to check at the door" opens the three checks for that kind of item.
  - *Words*: a paid goods deal uses the deal page's own "what happens now" words. A rider delivery adds "check it before you give your code"; a courier has no code and does not mention one.
  - *Abroad*: a buyer whose number is outside Nigeria is offered "add someone you trust to check it for you" (the trusted-person page), and once they have one the guide names that person. A parcel leaving Nigeria says it takes longer and that import duty is paid to the carrier, never through a link in a message.
  - *First deal done* (`lib/ui/first_deal/first_deal_done_screen.dart`): opens once when a first deal is released, instead of the rating card (it has its own Rate row). The trust score is the person's own, or no number if it can't be read. The invite line is the real reward from `CleerRules.referralReward` and `referralFriendDiscount`, not a fee-free deal. "Buy from … again" shows only for a shop order that can be ordered today. The guide's "What happens when it's done" opens the same page in the future tense with nothing to tap.
  - *Home* (`lib/ui/home/home/widgets/home_returning.dart`): under the summary card, for anyone who is not new: the next level with its perks as the Levels page lists them (the design's perks are examples), "Buy again", and "Coming up" (the next two dated things on open deals, in the phone's own time). Each shows only when it has something to say.
  - *Buy again backend*: growth action `buyAgain` (`amplify/functions/shared/reorder.ts`). The app names its newest finished purchases; the server returns the shop orders that can be bought today, one per listing. `RULES.comeBack.buyAgainCandidates` (12) and `buyAgainShown` (3), mirrored in `CleerRules`.
  - Not built: dated suggestions on "Coming up" for real accounts (birthdays, usual visits) need data that does not exist yet; the preview shows one.
  - Tests: `test/first_deal_rest_test.dart`, `amplify/functions/shared/reorder.test.ts`.

- **First deal: how it works, welcome, what is covered, what are you doing** (design `1796762494-ca24`; `lib/ui/first_deal/first_deal_screens.dart`):
  - *How it works*: the hold strip, the four steps, and rows to the guarantee, where the money is, fees and deadlines, the first-deal welcome and Cleer in numbers. Home's "How it works" opens it.
  - *First deal welcome*: three steps and "Your first deal is covered". Opened from a card on Home for someone with no deals yet, and from How it works. The design opens it straight after sign-up; the app goes to Home first, where the card is the first thing under the quick actions.
  - *What is covered*: what Cleer does today, by decision. No first-deal cover amount; "a person decides within 72 hours" and "the seller has 48 hours to answer first" come from `CleerRules`. The general guarantee keeps its own page and is linked.
  - *What are you doing?*: item (asks buying or selling), service, made to order, party or event, job in stages, buying from abroad, someone else receives. Each opens the existing set-up for that kind of deal. "Tell Ava" opens Support.
  - *Cleer in numbers* was already built with real totals and no reviews (`trust_more_screens.dart`), as decided.
  - Abroad: "Buying from abroad" and "Someone else will receive it" (a deal with the receiver in Nigeria) are both on the list; nothing on these pages assumes a Nigerian number.
  - Tests: `test/first_deal_test.dart`.
- **ID from day one, the shared-phone second check, the duplicate account page and number recovery** (design `1796753757-2ba7`, then `1796758649-d735`):
  - *ID from day one*: in production a phone-only account can transact nothing until its ID is verified. The `testing` branch and sandboxes keep the ₦50,000 allowance, and can rehearse the production rule with `ID_REQUIRED_FROM_DAY_ONE=true` (`shared/business-env.ts`, `shared/limits.ts`). The app reads the allowance from the server and never quotes one itself; with none it says “Verify your ID to start” on Home, Profile, the limit sheet and Verify ID. Sign-up is unchanged (phone, code, password, done); the first thing Home asks for is the ID. Design: the limit sheet, the NIN ladder and the abroad notice now show the production wording.
  - *Second check on a shared phone* (`ui/common/money_move_gate.dart`, `domain/services/money_check.dart`): “Ask again before money moves” is a real switch. When on, the payment page, adding a payout bank and removing one first ask for the phone's fingerprint or face, or the account password, which the server checks (`client-write` `confirmIdentity`). Releasing is not on the switch: it always needs the password. Two new design screens, *Confirm it’s you* and its password prompt.
  - *Duplicate account* (`shared/identity-verification-flow.ts`, `_OwnDuplicate` in `verify_identity_screen.dart`): the selfie is checked before an ID is said to be on another account. A stranger gets the ordinary “selfie didn’t match” answer. Only someone whose selfie clearly matches is shown “You already have a Cleer account” with that account's masked number and opening month. A close-but-not-clear match goes to review with no mention of the other account.
  - *Recycled numbers and recovery* (`shared/number-recovery.ts`), off unless `NUMBER_RECOVERY_ENABLED=true`:
    - *Start fresh*: at sign-up, a right code on a number that is another account's sign-in opens “This number was used on Cleer before”. Starting fresh moves the sign-in to the new account (Cognito's own alias move) and sign-up ends on Verify ID. The number passes to the new account in Cleer's records only once its holder has verified their own ID; the old account then gets no texts on it and is not found by it, and keeps its deals, money and identity. The design's three steps were reordered to the order this happens in.
    - *Recover*: “I no longer have that number” on the duplicate page moves the older account onto the number the person signed up with, closes the empty new account, signs out old sessions and starts the 24-hour release wait. They then set a new password. Two new design screens for the confirmation and the result.
    - Not exercised against a live Cognito pool: the tests use a stand-in that keeps Cognito's one-number-one-sign-in rule. Rehearse both flows on the testing deploy before switching on in production.
  - Deploy order: backend before an app build, because Verify ID now asks the server for three more fields.
  - Abroad (follow-up, design `1796758649-d735`). Every slice is checked for people outside Nigeria from here on.
    - *Recovery sets the password itself.* The “Move your account to this number?” prompt takes the new password and the server sets it in the same step, so no reset code has to reach an old email (Cognito sends reset codes to a confirmed email first) or a number in a country Cleer cannot text yet (+1 until `NANP_SMS_READY`). The result page then says “Log in”. Only if the password step fails after the move does it fall back to “Set a new password”.
    - *Forgot password* says to use the phone or email confirmed at sign-up, and opens on the email field on a phone where the last sign-in or sign-up used an email (`domain/services/sign_in_memory.dart`; only “email” or “phone” is kept, on the phone).
    - How a reset reaches someone abroad: confirmed by email, the code goes to that email; confirmed by WhatsApp, to WhatsApp; by SMS, a text; with both confirmed, always the email.
    - Tests: `test/abroad_forgot_password_test.dart`, the abroad cases in `test/own_duplicate_test.dart` and `amplify/tests/number-recovery.test.ts`.
  - Tests: `amplify/tests/day-one-id.test.ts`, `amplify/tests/number-recovery.test.ts`, `test/day_one_id_test.dart`, `test/money_check_test.dart`, `test/own_duplicate_test.dart`.
- **Home** (`home_screen.dart`, `escrow_summary_card.dart`, `quick_actions_section.dart`): the hero now shows only what the user paid that is still held, with the number of deals; money held for them as a seller has its own strip; open deals by stage; limit used beside the level; “Needs your action” sits above “Start a transaction”; smaller transaction cards. Logic in `domain/policies/home_deal_summary.dart`, tests in `test/home_deal_summary_test.dart`. Passes the pull request's checks.
- **Security, shared phone and ID states** (design `1796745675-2fb3` plus this slice's own design edits):
  - *Account & Security* rows: signed-in devices, add or verify email (gone once confirmed), change password, sharing this phone.
  - *Shared phone* (`shared_phone_screen.dart`, new): lock on close (the existing fingerprint or face lock), hide amounts on Home (kept on the phone, with an eye on Home to show them), hide notification details (saved on the account; a push then says only “You have an update”), sign out. “Ask again before money moves” is shown as always on, because the server asks for the password on every release.
  - *Under review* now gets the register's name from the backend, only for a name mismatch with a clear face match.
  - *Under 18*: its own page; nothing to retry.
  - Design brought in line with the code where the code was right: the agreement tick, the *346# hint, “This isn't me” under the result, the full selfie guidance. The “use your bank account” link is gone from the design: every working Nigerian bank account already has a BVN or NIN behind it.
  - Sign-up needed no change: the code already goes phone, code, password, done. `/signup/verify_id` is a leftover route nothing leads to.
  - The duplicate-account page, the recycled-number flow and the second check before paying or changing a bank were left out of this slice and are built in the one above.
- **Verify ID from Profile** (design content unchanged at `1796744764-694f`; `verify_identity_screen.dart`):
  - Opens straight on the entry page for someone not yet verified: NIN or BVN, the number, what Cleer does with it. NIN shows the three limits; BVN shows “What happens next”. Someone already verified still sees their level.
  - *Selfie*: “Take a selfie” with the guide as its lead.
  - *Verified*: the name now on the account and the new limit, then Done.
  - *Under review*: what did not match, both names when the register returned one, the limit that still applies.
  - Tests in `test/getting_started_test.dart`. Shared cards `KitSteps` and `KitFacts` in `cleer_kit.dart`.
- **Getting started, first slice** (design version `1796709749-a6ef`, follow-up at `1796741938-f0ae`):
  - *Opening screen* (`splash_screen.dart`): navy wash with two rings, the app tile, name, promise and “Payments by Flutterwave”. The spinner and the failed-start state stay, because the app needs them.
  - *Where your money is* (`trust_screens.dart`): the hold card, then the four steps under “What happens to it”. Fees & deadlines is opened from Profile only.
  - *Code screen* (`otp_help_row.dart`): wait on the left, WhatsApp on the right, “Code not arriving?” underneath.
  - *Code not arriving* (`code_not_arriving_screen.dart`, new): text again once the wait is over, WhatsApp, the DND note for Nigerian numbers (shortcode and keyword in `CleerRules`), the never-share note, change number.
  - *Forgot password*, *Add your email*, *Selfie did not match*: the design's wording, notes and second buttons.
  - *Check your email* (`verify_email_address_screen.dart`): where the code went, one line for “check spam, or send a new code in 0:42”, then the new code is one tap; “Verify email” and “Change email”.
  - Tests in `test/getting_started_test.dart`.
  - Follow-up (8 Dec, after review):
    - *Call me and read it out* now works: the code screen asks for one resend by voice, and the sign-in sender hands the code to Termii's voice call API (`shared/termii-voice.ts`). Nigerian numbers only, read in English. Off until `VOICE_OTP_ENABLED=true` is set at deploy (it uses `TERMII_SMS_BASE_URL` and the `TERMII_API_KEY` secret); the app shows the row only when the backend reports `voiceOtpEnabled`. Try one real call on the Termii account before switching it on: their reference shows two paths for this endpoint.
    - *Network name*: read from the number's range (`cleer_core/config/nigerian_networks.dart`). A ported number shows the network it was first issued on.
    - *DND note*: per network. MTN and Airtel text ALLOW to 2442, Glo CANCEL, T2 (9mobile) START; a range we do not know gets the regulator's ALLOW. It says the change can take up to a day.
    - *After a password reset*: no payout pause. Money a buyer releases in the 24 hours after a reset is sent when those 24 hours are up (`shared/password-reset-guard.ts`, `RULES.security`, mirrored in `CleerRules`). A new Cognito PostConfirmation function notes the reset. Payouts to a seller's own bank carry on; a new bank still waits 24 hours as before.
    - *Opening screen*: no spinner, as designed. The failed-start state stays and is now drawn in the design.
    - *Selfie did not match*: the design now says “tap Try again”, matching its own button and the code.
    - *Forgot password* keeps the phone/email switch and country picker by decision.

## Screen by screen

### 1 · Getting started

48 in code, 0 partly, 0 new.

| Design screen | Title | Status | Closest code file |
|---|---|---|---|
| Splash | Splash | In code | `splash/widgets/splash_screen.dart` |
| Splash-Failed | Splash · could not start | In code | `splash/widgets/splash_screen.dart` |
| Main | Onboarding | In code | `onboarding/widgets/onboarding_carousel.dart` |
| Referral-Landing | Referral link landing | In code | `referrals/widgets/referral_landing_screen.dart` |
| First-5-Proof | First deal · proof it is real | In code | `trust/trust_more_screens.dart` |
| Where-Money | Where your money is | In code | `trust/trust_screens.dart` |
| Signup-1-Phone | Create account | In code | `auth/create_account/widgets/create_account_form.dart` |
| Signup-2-Code | Verify Phone Number | In code | `auth/verify_phone_number/widgets/verify_phone_number_screen.dart` |
| Edge-SMS-Late | Code not arriving | In code | `auth/verify_phone_number/widgets/code_not_arriving_screen.dart` |
| Signup-3-NIN | Create a password | In code | `auth/create_password/widgets/create_password_screen.dart` |
| Signup-4-Done | Account secured | In code | `auth/registration_success/widgets/registration_success_screen.dart` |
| Signup-Abroad | Signing up from abroad | In code | `auth/abroad/abroad_signup_screens.dart` |
| Phone-Country | Phone number country | In code | `common/pickers.dart` |
| Bank-Check | Bank check | In code | `auth/abroad/bank_check_screen.dart` |
| ID-NIN | Verify your NIN | In code | `kyc/widgets/verify_identity_screen.dart` |
| ID-BVN | Verify with BVN | In code | `kyc/widgets/verify_identity_screen.dart` |
| ID-Selfie | Selfie check | In code | `kyc/widgets/verify_identity_screen.dart` |
| ID-Result | NIN verified | In code | `profile/profile/widgets/profile_screen.dart` |
| ID-Review | Under review | In code | `kyc/widgets/verify_identity_screen.dart` |
| ID-Failed | Verification failed | In code | `kyc/widgets/verify_identity_screen.dart` |
| Edge-ID-Duplicate | Already have an account | In code | `kyc/widgets/verify_identity_screen.dart` |
| Edge-ID-Recover | Move your account to this number? | In code | `kyc/widgets/verify_identity_screen.dart` |
| Edge-ID-Recovered | Account recovered | In code | `kyc/widgets/verify_identity_screen.dart` |
| Edge-ID-NIN-Used | NIN linked to someone else | In code | `kyc/widgets/verify_identity_screen.dart` |
| Edge-ID-Recycled | Phone number has a previous owner | In code | `auth/verify_phone_number/widgets/recycled_number_screen.dart` |
| Edge-ID-Underage | Under 18 | In code | `kyc/widgets/verify_identity_screen.dart` |
| Limit-Gate | Account limit reached | In code | `kyc/widgets/limit_gate.dart` |
| Login | Log in | In code | `auth/login/widgets/login_form.dart` |
| Quick-Unlock | Quick unlock | In code | `auth/quick_unlock/widgets/quick_unlock_screen.dart` |
| Forgot-Password | Forgot password | In code | `auth/login/widgets/login_form.dart` |
| Password | Change Password | In code | `auth/change_password/widgets/change_password_screen.dart` |
| Secure-Device | Secure this device | In code | `profile/account_security/widgets/new_device_screen.dart` |
| Sec-Devices | Signed-in devices | In code | `profile/account_security/widgets/signed_in_devices_screen.dart` |
| Security | Account & Security | In code | `profile/account_security/widgets/account_security_screen.dart` |
| Edge-Shared-Phone | Shared phone | In code | `profile/account_security/widgets/shared_phone_screen.dart` |
| Edge-Money-Check | Confirm it’s you | In code | `common/money_move_gate.dart` |
| Edge-Money-Password | Confirm with your password | In code | `common/money_move_gate.dart` |
| Edge-ID-Takeover | Account locked for safety | In code (switched off) | `security/takeover/takeover_screens.dart` |
| Email-Add | Add email | In code | `auth/forgot_password/widgets/request_code_step.dart` |
| Email-Verify | Verify email | In code | `auth/verify_email_address/widgets/verify_email_address_screen.dart` |
| First-1-Welcome | First deal · welcome | In code | `first_deal/first_deal_screens.dart` |
| Home | Home | In code | `home/home/widgets/quick_actions_section.dart` |
| How-It-Works | How Cleer works | In code | `first_deal/first_deal_screens.dart` |
| Back-1-Home | Come back · what Home adds | In code | `home/home/widgets/home_returning.dart` |
| Deal-Kind | Start · what kind of deal | In code | `first_deal/first_deal_screens.dart` |
| First-2-Guide | First deal · guided step by step | In code | `first_deal/first_deal_guide_screen.dart` |
| First-3-Covered | First deal · what is covered | In code | `first_deal/first_deal_screens.dart` |
| First-4-Done | First deal · done | In code | `first_deal/first_deal_done_screen.dart` |

### 2 · Buyer journey

62 in code, 20 partly, 1 new.

| Design screen | Title | Status | Closest code file |
|---|---|---|---|
| Nearby | Find a product | In code | `storefront/widgets/nearby_storefronts_screen.dart` |
| Find-How | How Find works | In code | `home/home/widgets/trust_score_explainer_sheet.dart` |
| Find-Edit | Find · change what you want | In code | `storefront/find/find_edit_screen.dart` |
| Find-Ask | Find · ask sellers for a price | In code | `storefront/find/find_ask_screen.dart` |
| Nearby-Service | Find a service | In code | `storefront/widgets/nearby_storefronts_screen.dart` |
| Find-Edit-Service | Find · change the job | In code | `storefront/find/find_edit_screen.dart` |
| Find-Quotes | Find · ask for quotes | In code | `storefront/find/find_ask_screen.dart` |
| Store-Public | Shop, as a buyer sees it | In code | `storefront/widgets/public_storefront_screen.dart` |
| Store-Questions | Questions on a listing | In code | `storefront/widgets/listing_questions.dart` |
| Trust-Verify | Trust · a buyer checks a badge | In code | `security/check_seller/check_seller_screen.dart` |
| Trust-Public | Trust · public seller page (no login) | In code | `storefront/widgets/storefront_shared.dart` |
| Deal-1-Details | Create deal · details | In code | `agreements/create_agreement/widgets/steps/agreement_setup_step.dart` |
| Deal-2-Terms | Create deal · release | In code | `agreements/create_agreement/widgets/steps/additional_details_step.dart` |
| Deal-3-Review | Create deal · review | In code | `agreements/create_agreement/widgets/steps/agreement_review_step.dart` |
| Deal-4-Share | Link ready | In code | `agreements/create_agreement/widgets/steps/agreement_created_step.dart` |
| WA-Share | Shared deal link, as the seller sees it | In code | `amplify/functions/link-preview/`, `shared/link-preview.ts`, `web/index.html` |
| Sec-Locked-Link | Locked link (code to open) | In code | `agreements/accept_agreement/widgets/steps/agreement_details_step.dart` |
| Deal-5-Accept | Accept deal (seller) | In code | `agreements/accept_agreement/widgets/steps/agreement_details_step.dart` |
| Both-1-Buyer | 1 · Offer sent (buyer) | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |
| Both-1-Seller | 1 · Offer received (seller) | In code | `agreements/agreement_details/widgets/deal_money_strip.dart` |
| Edge-Limit-Mid | Deal goes over your limit | In code | `kyc/widgets/limit_mid_screen.dart` |
| Pay-1-Confirm | Choose how to pay | In code | `payment_orchestrator/widgets/payment_orchestrator_view.dart` |
| Del-Address | Buyer · delivery address | In code | `delivery/widgets/delivery_address_form.dart` |
| Fee-2-Checkout | Fees · shown at checkout (proposal) | In code (proposal, switched off) | `agreements/create_agreement/widgets/fee_breakdown_card.dart` |
| Pay-2-Transfer | Pay with bank transfer | In code | `payment_orchestrator/widgets/steps/pay_with_bank_transfer_step.dart` |
| PayPath-Card | Payment · card | In code | `payment_orchestrator/widgets/payment_orchestrator_view.dart` |
| Pay-Card-Page | Payment · secure card page | In code | `payment_orchestrator/widgets/steps/authorizing_web_view.dart` |
| PayPath-USSD | Payment · USSD | In code | `payment_orchestrator/widgets/steps/pay_with_ussd_step.dart` |
| PayPath-OPay | Payment · OPay app | In code | `payment_orchestrator/widgets/payment_orchestrator_view.dart` |
| PayPath-Foreign | Payment · foreign card | In code | `payment_problems/pay_help_screens.dart` |
| PayPath-Slow | Payment · bank is slow | In code | `payment_orchestrator/widgets/payment_orchestrator_view.dart` |
| Pay-3-Secured | Payment confirmed | In code | `payment_orchestrator/widgets/payment_orchestrator_view.dart` |
| Pay-4-Deal | Deal details | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |
| Both-2-Buyer | 2 · Paid and held (buyer) | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |
| Both-2-Seller | 2 · Paid, send the item (seller) | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |
| PayPath-Failed | Payment · not confirmed | In code | `payment_orchestrator/widgets/payment_orchestrator_view.dart` |
| Edge-USSD-Timeout | USSD payment timed out | In code | `payment_problems/pay_help_screens.dart` |
| Edge-Pay-Debited | Debited, not confirmed | In code | `payment_problems/payment_problem_screens.dart` |
| Edge-Pay-Name | Paid from another name | In code | `payment_problems/payment_problem_screens.dart` |
| Edge-Pay-Under | Underpaid transfer | In code | `payment_problems/payment_problem_screens.dart` |
| Edge-Pay-Over | Overpaid transfer | In code | `payment_problems/payment_problem_screens.dart` |
| Edge-Pay-Reversed | Card payment reversed | In code | `payment_problems/payment_problem_screens.dart` |
| Both-3-Buyer | 3 · On its way (buyer) | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |
| Both-3-Seller | 3 · On its way (seller) | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |
| Del-2-Track | Delivery (buyer) | In code | `delivery/widgets/delivery_screen.dart` |
| Out-Courier | Courier’s own tracking page | In code | `delivery/widgets/delivery_edge_screens.dart` |
| RWA-Everyone | What buyer and seller see meanwhile | In code | `amplify/functions/shared/rider-web.ts` (timeline steps), `delivery/widgets/delivery_screen.dart` (ProofTimeline), `deal_money_strip.dart` |
| Path-Rider | Delivery · rider | In code | `delivery/widgets/delivery_screen.dart` |
| Path-Bus | Delivery · bus park | In code | `delivery/widgets/delivery_screen.dart` |
| Path-Meetup | Delivery · meetup | In code | `delivery/widgets/delivery_screen.dart` |
| Path-Abroad | Delivery · shipped abroad | In code | `delivery/widgets/delivery_screen.dart` |
| Edge-Del-See-First | Want to see it before paying | In code | `payment_problems/pay_help_screens.dart` |
| Path-Failed | Delivery · failed, going back | In code | `delivery/widgets/delivery_screen.dart` |
| Edge-Del-Lost | Courier lost the parcel | In code | `delivery/widgets/delivery_edge_screens.dart` |
| Both-4-Buyer | 4 · Check and release (buyer) | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |
| Both-4-Seller | 4 · Waiting for the check (seller) | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |
| Del-3-Release | Release money | In code | `agreements/agreement_details/widgets/release_funds_bottom_sheet.dart` |
| Cash-2-Door | Cash flow · paid at the door | In code | `delivery/widgets/delivery_edge_screens.dart` (DoorReleaseCard) |
| Del-4-Done | Money released | In code | `agreements/agreement_details/widgets/rate_counterparty_sheet.dart` |
| Both-5-Buyer | 5 · Released (buyer) | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |
| Both-5-Seller | 5 · Paid out (seller) | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |
| Statements | Receipt | In code | `statements/statement_screens.dart` |
| Edge-Del-Silent | Buyer hasn’t confirmed | In code | `delivery/widgets/delivery_edge_screens.dart` (SilentBuyerCard) |
| Edge-Del-Late | Problem reported late | In code | `delivery/widgets/delivery_edge_screens.dart` |
| Deal-Cancel | Ask to cancel | In code | `cancel/cancel_widgets.dart` |
| Edge-Cancel-Asked | They want to cancel (seller) | In code | `agreements/agreement_details/widgets/deal_money_strip.dart` |
| Edge-Cancel-Check | Cancellation being checked | In code | `agreements/agreement_details/widgets/deal_money_strip.dart` |
| Edge-Refund | Refund on its way | In code | `statements/statement_screens.dart` |
| Edge-Del-Return | Refund needs the item back | In code | `disputes/widgets/dispute_money_card.dart` |
| Dispute-1-Raise | Raise Dispute | In code | `disputes/widgets/dispute_screen.dart` |
| Dispute-2-Review | Dispute in review | In code | `disputes/widgets/dispute_screen.dart` |
| Edge-Dispute-Decided | Dispute decided (split) | In code | `disputes/widgets/dispute_money_card.dart` |
| Complaint | Make a complaint | In code | `trust/complaint_screen.dart` |
| Verify-Link | Scam Shield | In code | `security/verify_link/verify_link_screen.dart` |
| Scam-Check | Scam Shield results | In code | `security/verify_link/verify_link_screen.dart` |
| Scam-Fake-Staff | Scam · fake Cleer staff | In code | `chat/widgets/agreement_chat_screen.dart` |
| Scam-Link | Scam · suspicious link in chat | In code | `chat/widgets/chat_link_guard.dart` |
| Scam-Off-Platform | Scam · asked to pay outside Cleer | In code | `chat/widgets/agreement_chat_screen.dart` |
| Scam-Fake-Alert | Scam · fake payment alert | In code | `payment_problems/payment_problem_screens.dart` (FakeAlertWarning) |
| Back-2-Reorder | Come back · order again in one tap | In code | `storefront/reorder/reorder_screen.dart` |
| Back-3-Reminders | Come back · reminders that are useful | In code | `home/reminders/reminders_screen.dart` |
| Back-4-Notifications | Come back · notification wording | In code | `amplify/functions/shared/notification-copy.ts` |
| Back-5-Level | Come back · level progress | In code | — |

### 3 · Abroad and family

7 in code, 14 partly, 1 new.

| Design screen | Title | Status | Closest code file |
|---|---|---|---|
| Abroad-Buying | Buying from abroad | In code | `abroad/abroad_screens.dart` |
| Abroad-1-Where | Abroad · where should it go | In code | `create_agreement/widgets/steps/additional_details_step.dart` (where it goes) |
| Abroad-2-Seller | Abroad · check the seller | In code | `abroad/seller_check_screen.dart` |
| Abroad-3-Address | Abroad · your address | In code | `delivery/widgets/delivery_address_form.dart` |
| Addr-Country | Address · choose the country | In code | `delivery/widgets/delivery_address_form.dart` |
| Addr-US | Address · United States | In code | `delivery/widgets/delivery_address_form.dart` |
| Addr-CA | Address · Canada | In code | `delivery/widgets/delivery_address_form.dart` |
| Addr-AE | Address · United Arab Emirates | In code | `delivery/widgets/delivery_address_form.dart` |
| Addr-GH | Address · Ghana | In code | `delivery/widgets/delivery_address_form.dart` |
| Addr-DE | Address · Germany | In code | `delivery/widgets/delivery_address_form.dart` |
| Abroad-4-Total | Abroad · the full price before you pay | In code | `abroad/abroad_screens.dart` (AbroadTotalScreen) |
| Abroad-5-Proof | Abroad · packing proof | In code | `abroad/abroad_screens.dart` |
| Abroad-6-Track | Abroad · tracking, both time zones | In code | `abroad/abroad_screens.dart` |
| Out-DHL | DHL’s own tracking page (abroad) | In code | `abroad/abroad_screens.dart` |
| Abroad-7-Customs | Abroad · held at customs | In code | `abroad/abroad_screens.dart` |
| Abroad-8-Check | Abroad · arrived, check and release | In code | `abroad/abroad_screens.dart` (AbroadCheckCard) |
| Abroad-9-Seller | Abroad · the seller’s side | In code | `delivery/widgets/seller_delivery_choice.dart` (AbroadPaidSteps, manual carrier price) |
| Abroad-10-Protect | Abroad · how it stays honest | In code | `abroad/abroad_screens.dart` |
| Trusted-Setup | Trusted person · set up | In code | `trusted/trusted_person_screens.dart` |
| Trusted-Link | Trusted person · their link | In code | `trusted/trusted_person_screens.dart` |
| Trusted-Report | Trusted person · report a problem | In code | `trusted/trusted_person_screens.dart` |
| Trusted-Done | Trusted person · what the buyer sees | In code | `trusted/trusted_person_screens.dart` |

### 4 · Seller journey

27 in code, 22 partly, 4 new.

| Design screen | Title | Status | Closest code file |
|---|---|---|---|
| Business-Verify | Business verification | In code | `kyb/widgets/business_verification_screen.dart` |
| Payout | Bank account | In code | `profile/payout_destination/widgets/payout_destination_screen.dart` |
| Payout-Add | Add Bank Account | In code | `profile/payout_destination/widgets/add_bank_account_bottom_sheet.dart` |
| Storefront | My storefront | In code | `storefront/widgets/my_storefront_screen.dart` |
| Store-Location | Storefront · where buyers find you | In code | `storefront/widgets/store_location_screen.dart` |
| Listing-New | New listing | In code | `storefront/widgets/my_storefront_screen.dart` |
| Seller-Badge | Seller badge | In code | `badge/widgets/seller_badge_screen.dart` |
| Business-Tools | Business tools | In code | `storefront/widgets/my_storefront_screen.dart` |
| Trust-Share | Trust · take your badge anywhere | In code | `badge/widgets/trust_share_screen.dart` |
| Store-Wanted | Wanted near you (seller) | In code | `storefront/widgets/wanted_near_you_screen.dart` |
| Bring-1-Rewards | Bring buyers · seller rewards | In code | `bring/bring_screens.dart` |
| Bring-2-Tell | Bring buyers · tell my customers | In code | `bring/bring_screens.dart` |
| Bring-3-Message | Bring buyers · what the customer gets | In code | — |
| Bring-4-Results | Bring buyers · results | In code | `bring/bring_screens.dart` |
| Pay-Links | Payment links | In code | `payment_links/widgets/payment_links_screen.dart` |
| Pay-Link-New | Create payment link | In code | `payment_links/widgets/create_payment_link_sheet.dart` |
| Pay-Link-Detail | Payment link detail | In code | `payment_links/widgets/payment_link_detail_screen.dart` |
| PayBtn-1-Kit | Pay via Cleer · kit for one product | In code | `payment_links/pay_code/pay_kit_screens.dart` |
| PayBtn-2-Website | Pay via Cleer · on a website | In code | `payment_links/widgets/pay_via_cleer_guide.dart` |
| PayBtn-3-Image | Pay via Cleer · on a picture or flyer | In code | `payment_links/pay_code/pay_kit_screens.dart` |
| PayBtn-4-Video | Pay via Cleer · in a video | In code | `payment_links/pay_code/pay_kit_screens.dart` |
| PayBtn-5-Code | Pay via Cleer · buyer types the code | In code | `payment_links/pay_code/pay_code_entry_screen.dart` |
| QR-Scan | Scan a pay code | In code | `payment_links/pay_code/pay_code_entry_screen.dart` |
| Pay-Link-Checkout | Payment link checkout (buyer) | In code | `payment_links/checkout/payment_link_checkout_screen.dart` |
| PayBtn-6-Checkout | Pay via Cleer · one-page checkout | In code (switched off) | `payment_links/guest/guest_checkout_screens.dart` |
| PayBtn-7-Rest | Pay via Cleer · paid, Cleer does the rest | In code (switched off) | `payment_links/guest/guest_checkout_screens.dart` |
| PayBtn-8-Seller | Pay via Cleer · the seller’s side | In code | `payment_links/widgets/payment_link_detail_screen.dart`, `shared/link-sales.ts` |
| Guard-1-Create | Guard · turning on a pay code | In code | `payment_links/pay_code/pay_code_guard_screens.dart` |
| Guard-2-Proof | Guard · live proof photo | In code | `payment_links/pay_code/pay_code_guard_screens.dart` |
| Guard-3-Review | Guard · being checked | In code | `payment_links/pay_code/pay_code_guard_screens.dart` |
| Guard-4-Buyer | Guard · who you are paying | In code | `payment_links/pay_code/buyer_guard_screens.dart` |
| Guard-5-Stop | Guard · names don’t match | In code | `payment_links/pay_code/buyer_guard_screens.dart` |
| Guard-6-Paused | Guard · this code is paused | In code | `payment_links/pay_code/buyer_guard_screens.dart` |
| Guard-7-Copied | Guard · someone copied your advert | In code | `payment_links/pay_code/pay_code_guard_screens.dart` |
| Guard-8-Limits | Guard · limits by trust score | In code | `payment_links/pay_code/pay_code_guard_screens.dart` |
| Del-Choice | Seller · how will you send it | In code | `delivery/widgets/seller_delivery_choice.dart` |
| Del-Shipped | Seller · send the item | In code | `delivery/widgets/mark_as_shipped_view.dart` |
| Del-1-Share | How will you send it? (seller) | In code | `delivery/widgets/seller_delivery_choice.dart` |
| Cash-1-Options | Cash flow · when do you get paid | In code | `get_paid/get_paid_screens.dart` (PaidWhenScreen) |
| Cash-3-Early | Cash flow · early payout for trusted sellers | Not built: owner decision | — |
| Cash-4-Coming | Cash flow · money coming to you | In code | `get_paid/get_paid_screens.dart` (MoneyComingScreen) |
| Edge-Payout-Failed | Payout failed | In code | `get_paid/get_paid_screens.dart` (PayoutFailedScreen) |
| Fees-Deadlines | Fees and deadlines | In code | `trust/trust_screens.dart` (FeesDeadlinesScreen) |
| Fee-1-Plan | Fees · a simple plan (proposal) | In code (proposal, switched off) | `fees/fee_plan_screen.dart` |
| Fee-3-Levels | Fees · levels, faster releases and cashback (proposal) | In code (proposal, switched off) | — |
| Biz-Books | My books | In code | `business/widgets/business_books_screen.dart` |
| Biz-Expense | Record an expense | In code | `business/widgets/business_books_screen.dart` |
| Biz-Stock | Stock | In code | `storefront/widgets/storefront_grow_tab.dart` (stock), `shared/storefront-stock.ts` |
| Biz-Customers | Customers | In code | `business/tools/real_tools.dart` |
| Biz-Autopilot | Autopilot rules | In code | `business/tools/real_tools.dart` |
| Biz-Staff | Shop team | In code | `business/tools/staff_tools.dart` (RealStaffScreen) |
| Staff-Invite | Shop team · invite | In code | `business/tools/staff_tools.dart` (StaffInviteScreen) |
| Deal-Stages | Deal in stages | In code | `agreements/agreement_details/widgets/agreement_details_screen.dart` |

### 5 · Service providers

3 in code, 15 partly, 2 new.

| Design screen | Title | Status | Closest code file |
|---|---|---|---|
| Svc-1-Work | Service · what do you do | In code | `service/service_setup_screens.dart` |
| Svc-2-Prices | Service · prices by voice | In code | `service/service_setup_screens.dart` |
| Svc-3-Poster | Service · shop poster to scan | In code | `service/service_setup_screens.dart` |
| Svc-4-Book | Service · the customer books | In code | `service/service_booking_screens.dart` |
| Svc-5-Today | Service · today’s customers | In code | `service/service_booking_screens.dart` |
| Biz-Bookings | Bookings | In code | `service/service_booking_screens.dart` |
| Svc-6-Collect | Service · finished, get paid | In code | `service/service_booking_screens.dart` |
| Svc-8-Money | Service · my money | In code | `service/service_booking_screens.dart` |
| Dep-1-Kind | Deposit · what is the order | In code | `service/service_deposit_screens.dart` |
| Dep-2-Setup | Deposit · set the deposit | In code | `service/service_deposit_screens.dart` (DepSetupScreen) |
| Dep-3-Customer | Deposit · what the customer sees | In code | `service/service_deposit_screens.dart` (OrderTermsCard) |
| Dep-4-Serious | Deposit · paid, customer is serious | In code | `service/service_deposit_screens.dart` (DepOrderScreen) |
| Dep-6-Cancel | Deposit · the customer cancels | In code | `service/service_deposit_screens.dart` |
| Dep-7-NoShow | Deposit · customer didn’t come | In code | `service/service_deposit_screens.dart`, `amplify/functions/shared/deposit-no-show.ts` |
| Svc-7-Tailor | Service · tailor job in stages | In code | `service/service_staged_screens.dart`, `amplify/functions/shared/job-reminders.ts` |
| Dep-5-Owambe | Deposit · owambe in three parts | In code | `service/service_staged_screens.dart` |
| Biz-Quote | Quote becomes a paid job | In code | `service/service_staged_screens.dart` |
| Stage-Edit | Quote · edit a stage | In code | `service/service_staged_screens.dart` |
| Svc-9-WhatsApp | Service · run it by voice note | In code | `shared/wa-bot/voice-deal.ts`, `shared/deal-invite.ts`, `shared/wa-media.ts`, `shared/speech.ts` (hearVoiceNote) |
| Svc-10-Help | Service · help from a person | In code | `service/service_help_screens.dart` |

### 6 · Rider journey

4 in code, 14 partly, 0 new.

| Design screen | Title | Status | Closest code file |
|---|---|---|---|
| Rider-Texts | Texts the rider gets | In code | `amplify/functions/shared/rider-texts.ts` |
| Rider-Intro | Rider · how it works | In code | `amplify/functions/shared/rider-web.ts` |
| Rider-Job | Rider · new job | In code | `amplify/functions/shared/rider-web.ts` |
| Rider-Wait | Rider · wait for the fee | In code | `amplify/functions/shared/rider-web.ts` |
| Rider-Pickup | Rider · go to pickup | In code | — |
| Rider-Code | Rider · pickup code | In code | `amplify/functions/shared/rider-web.ts` |
| Rider-Deliver | Rider · delivering | In code | `amplify/functions/shared/rider-web.ts` |
| Rider-Door | Rider · get the buyer’s code | In code | `amplify/functions/shared/rider-web.ts` |
| Rider-Paid | Rider · delivered, get paid | In code | — |
| Rider-Bank | Rider · add bank to get paid | In code | `amplify/functions/shared/rider-web.ts` |
| Rider-Problem | Rider · couldn’t deliver | In code | `amplify/functions/shared/rider-web.ts` |
| Rider-USSD | Rider · basic phone (USSD and call) | In code | — |
| RWA-Language | Rider on WhatsApp · language | In code | `amplify/functions/shared/wa-bot/rider-chat.ts` |
| RWA-Job | Rider on WhatsApp · job and fee | In code | — |
| RWA-Pickup | Rider on WhatsApp · pickup code | In code | — |
| RWA-Door | Rider on WhatsApp · buyer’s code | In code | — |
| RWA-Paid | Rider on WhatsApp · paid, next job | In code | — |
| RWA-Problem | Rider on WhatsApp · couldn’t deliver | In code | `amplify/functions/shared/wa-bot/rider-chat.ts` |

### 7 · Cleer on WhatsApp

5 in code, 6 partly, 1 new.

| Design screen | Title | Status | Closest code file |
|---|---|---|---|
| WA-Hero | Cleer on WhatsApp (in app) | In code | `whatsapp/connect_whatsapp_screen.dart` |
| WA-Chat-Welcome | Chat · first message | In code | `amplify/functions/shared/wa-bot/assistant.ts` |
| WA-Connect | Connect WhatsApp (in app) | In code | `whatsapp/connect_whatsapp_screen.dart` |
| WA-Chat-Menu | Chat · connected, main menu | In code | `amplify/functions/shared/wa-bot/` |
| WA-Chat-Deals | Chat · my deals and one deal | In code | `amplify/functions/shared/wa-bot/assistant.ts` |
| WA-Chat-Start | Chat · start a deal | In code | `amplify/functions/shared/wa-bot/` |
| WA-Chat-Pay | Chat · pay, then held | In code | `amplify/functions/shared/wa-bot/seller-cards.ts` |
| WA-Chat-Seller | Chat · what the seller gets | In code | `amplify/functions/shared/wa-bot/seller-cards.ts` |
| WA-Chat-Release | Chat · confirm and release | In code | `amplify/functions/shared/wa-bot/` |
| WA-Pin | Secure PIN page (from WhatsApp) | In code | `whatsapp/whatsapp_pin_screen.dart` |
| WA-Chat-Problem | Chat · report a problem | In code | `amplify/functions/shared/whatsapp-support-store.ts` |
| WA-Chat-More | Chat · more options | In code | `amplify/functions/shared/wa-bot/assistant.ts` |

### 8 · Account, trust and records

15 in code, 8 partly, 3 new.

| Design screen | Title | Status | Closest code file |
|---|---|---|---|
| Deals-List | Deals | In code | `agreements/extensions/agreement_ui_extensions.dart` |
| Deals-Completed | Deals · completed | In code | `agreements/agreements/widgets/agreements_screen.dart` |
| Edge-Empty | No deals yet | In code | `agreements/create_agreement/widgets/create_agreement_screen.dart` |
| Activity | Activity | In code | `home/activity_timeline/widgets/activity_timeline_screen.dart` |
| Alerts-Map | All alerts · what each one opens | In code, two alerts wait on a carrier feed | `docs/ALERTS-MAP.md`, `amplify/functions/shared/takeover-lock.ts` |
| Activity-Detail | Activity detail | In code | `home/activity_timeline/widgets/activity_details_screen.dart`, `growth-action/v6-actions.ts` (activityDetails) |
| Deal-Chat | Deal chat | In code | `chat/widgets/agreement_chat_screen.dart` |
| Statements-List | Statements and receipts | In code | `statements/statement_screens.dart` |
| Profile | Profile | In code | `profile/profile/widgets/profile_screen.dart` |
| Guarantee | Cleer guarantee | In code | `trust/trust_more_screens.dart` |
| Big-Deal | Big deal protection | In code | `trust/trust_more_screens.dart` |
| Trust-Score | Cleer Levels | In code | `levels/widgets/levels_screen.dart` |
| Trust-Colours | Trust score · colour by band | In code | `trust/score_history_screen.dart` |
| Trust-Everywhere | Trust score · where the colour shows | In code | `home/home/widgets/escrow_summary_card.dart` |
| Trust-Change | Trust score · it went down | In code | `apps/cleer_user/lib/routing/routes.dart` |
| Referrals | Refer & earn | In code | `referrals/widgets/referrals_screen.dart` |
| Wallet | Wallet (coming soon) | In code | `wallet/widgets/wallet_screen.dart` |
| Notifications | Notifications | In code | `profile/manage_notifications/widgets/manage_notifications_screen.dart` |
| Edge-Language | Language and read aloud | In code | `profile/language_settings_screen.dart` |
| Data-Privacy | Data and privacy | In code | `policies/policy_screens.dart` (PrivacyScreen) |
| Legal-Terms | Terms of Service | In code (wording from counsel to come) | `ui/policies/policy_screens.dart` (LegalDocScreen), `cleer_core/data/policies.dart` (legalTexts) |
| Legal-Privacy | Privacy Policy | In code (wording from counsel to come) | `ui/policies/policy_screens.dart` (LegalDocScreen), `cleer_core/data/policies.dart` (legalTexts) |
| Support | Support chat (Ava) | In code | `support/widgets/support_chat_screen.dart` |
| Account-Close | Close account | In code | `profile/close_account/exit_survey_sheet.dart` |
| Edge-Offline | Offline: what still works | In code | `core/widgets/offline_money.dart` |
| Edge-Error | Could not load | In code | `agreements/create_agreement/widgets/create_agreement_screen.dart` |

### 9 · Web, agents and staff

4 in code, 5 partly, 0 new.

| Design screen | Title | Status | Closest code file |
|---|---|---|---|
| Web-Home | Web · Home | In code | `home/home/widgets/quick_actions_section.dart` |
| Web-Find | Web · Find a product | In code | `apps/cleer_user/lib/domain/policies/find_sort.dart` |
| Agent-1-Home | Agent · today | In code | `agents/agent_screens.dart` |
| Agent-2-Setup | Agent · setting up a seller | In code | `agents/agent_screens.dart` |
| Agent-3-Consent | Agent · what the seller approves | In code | `agents/agent_screens.dart` |
| Agent-4-Badge | Agent · proving the agent is real | In code | `agents/agent_screens.dart` |
| Agent-5-Followup | Agent · follow-ups | In code | `agents/agent_screens.dart` |
| Admin-Overview | Staff console · Overview | In code | `apps/cleer_admin/lib/ui/pages/overview_page.dart` |
| Guard-9-Staff | Guard · staff review of pay codes | In code | `apps/cleer_admin/lib/ui/pages/pay_codes_page.dart` |

## Money and safety boards, checked against the code (10 Dec 2026)

Each board's sentences were compared with the app (scripts/design-audit.py), and the gaps fixed or explained.

- *Fixed*:
  - **Edge-Payout-Failed** now uses the board's words: "We couldn’t pay your bank", "{bank} ••••7730 rejected the transfer… It has not gone back to the buyer", "Reason from the bank", "We’ll try again · Automatically, {time}", "Payouts only go to an account in your verified name", "Use another bank account", "Try this account again".
  - **Edge-Cancel-Asked / Edge-Cancel-Check**: the money strip says the money stays held while a cancel waits ("until you reply or Cleer decides"; "it returns to you once the check passes"), and what the other person sees (`dealMoneyCopy(cancel:)`).
  - **Scam-Fake-Alert**: "Report a fake alert" sends the buyer to staff once (`FAKE_ALERT`, seller of an unpaid deal only).
  - **Edge-Del-Silent**: the deadline line names the proof ("the buyer’s code was accepted at the door", "the courier’s delivery record").
- *Kept different, on purpose*:
  - **Scam-Fake-Alert** "Remind the buyer to pay" is the waiting card's "Send reminder" on the same page, so it isn't repeated.
  - **Edge-Del-Lost** says the buyer is refunded minus the payment fee, not "in full": the 2% gateway fee isn't refunded on any cancelled paid deal (Fees policy).
  - **Guard-6-Paused** says "We’ll let you know" where the board says "We’ll text you": the result comes as an alert in Cleer.
  - **Guard-2-Proof** has no "Code in frame ✓": Cleer doesn't read the code in the photo, so it can't claim it.
- *Left out because they are samples, not product text*: the sample chat messages on Scam-Fake-Staff and Scam-Off-Platform, the sample dispute on Dispute-2-Review, "[your domain]" links and "Lagos phone hub" on Guard-4 and Guard-5, and Guard-8's note to the risk team.

## Rider boards, checked against the code (10 Dec 2026)

- *Built here (RWA-Everyone)*:
  - The buyer's and seller's delivery timeline now shows each rider step and who recorded it: "Rider accepted the job", "Rider’s fee secured" (Cleer), "Rider arrived at pickup", "Parcel collected · Seller’s 4-digit code accepted", "At the buyer’s gate", "Delivered with the buyer’s code".
  - The first three are new delivery events (`RIDER_ACCEPTED`, `RIDER_FEE_SECURED`, `RIDER_AT_PICKUP`), recorded once each and kept in the proof chain.
  - Steps that used to show their raw names ("AT_DOOR", "NOT_DELIVERED", "RETURNED", "NO_SHOW", meetup changes) now have names.
  - While a rider carries the parcel, the money strip says the money waits for the buyer's code, and that neither side sees the rider's bank details or ID.
- *Already built*. The audit missed these because the text is split across lines or uses WhatsApp's bold markers:
  - the rider page's "Delivered. Add your bank to receive your fee";
  - WhatsApp's "✅ *Delivered. Thank you.*";
  - the USSD menu, which re-opens at the job's current step after a timeout;
  - Cleer calling the rider with the board's script;
  - texts in Pidgin when the seller picks it.
- *Samples, not product text*: the addresses, items and distances on Rider-Job, Rider-Pickup, Rider-Deliver and the RWA boards; the map apps' "Opening…" labels.

## Abroad, address and delivery-path boards, checked against the code (10 Dec 2026)

- *Built here*:
  - **Abroad-8-Check**: once a parcel shipped abroad arrives, the buyer's deal page shows the time left to check it (local and Lagos time), "Before you release" (film the opening, compare with the packing photos, switch it on), and that the money stays held. Release and report are the page's own buttons.
  - **Abroad-9-Seller**: "When you’re paid", four steps under the seller's DHL, UPS or FedEx price.
  - **Addr-***: the abroad address sheet says "The seller sees your address only after you pay" (the server shows it only once paid) and its button is "Ask the seller for the shipping price" (saving sends it to the seller to price).
  - **Abroad-1-Where**: the destination choice says "DHL, UPS or FedEx, with tracking · 72 hours to check it" and "Their photos count as evidence".
- *Kept different, on purpose*:
  - The board says Cleer "checks the tracking number with the carrier". It only checks the number's format and links to the carrier's own page; there is no carrier feed. So the seller's step says "The buyer follows it on the carrier’s own tracking page". "How it stays honest" no longer says a seller can't use a made-up number: they could.
  - Abroad-6 and 7 (cleared Nigerian customs, UK customs, a DHL scan and signature, "your parcel is at UK customs") need carrier scans Cleer doesn't get. The customs page asks "Is your parcel at customs?" instead.
  - Abroad-8's "Battery, camera, SIM and network" is for a phone. The card says "Everything you agreed should work, like…".
- *Not built*: Abroad-5's per-photo captions ("Item + code", "Serial number") and "Serial ends …4F7Q · matches the listing". The seller would have to label each photo and record a serial number, and nothing stores either yet.
- *Samples*: the bus park names and dates on Path-Bus. Path-Failed's money line was already there ("still held safely. Nobody has been paid").

## Deposit, service and WhatsApp boards, checked against the code (10 Dec 2026)

- *Already built, with wording that says what really happens*. The audit counts these as gaps because the words differ from the board:
  - **Deposits** (Dep-2 to Dep-6): the deposit is released when the seller taps "I have started" and the customer confirms, or on its own after the reply window. It isn't "sent to your bank in the morning". The early-start note names the trust score from the rules.
  - **Services**:
    - Svc-6: the money comes "when their time to check ends", not "2 hours after the booking time".
    - Svc-8: payouts go "when each job is finished", not "every evening".
    - Biz-Bookings: the no-show claim is a percentage of the price from the rules, after the rules' minutes.
    - Svc-10: "Ask Cleer to call me" in place of "Call Cleer", because Cleer has no public phone line.
  - **WhatsApp** (WA-Chat-*): every card and line is in the bot (`wa-bot/assistant.ts`, `seller-cards.ts`). The audit misses WhatsApp's `*bold*` and emoji.
  - **Svc-3**: "No scan? Text SUNNY to [short code]" waits for an SMS short code.
- *Fixed here*: **WA-Share**. A Cleer link pasted into WhatsApp used to preview as "cleer · A new Flutter project". The web page now names Cleer and says the money is held until delivery.
- *Needs a decision*:
  - **WA-Share's per-deal preview**: built (owner decision, 10 Dec 2026). See "Deal link previews" below.
  - **Svc-9-WhatsApp, run a business by voice note**: built (owner decision, 10 Dec 2026). See "Deals from WhatsApp voice notes" below.

## Deal link previews (WA-Share, owner decision 10 Dec 2026)

- *What a shared link shows*: "Tunde wants to pay you through Cleer · Held safely by Cleer until delivery. Open the link to see the deal and accept." A seller's request reads "Adaeze asked you to pay through Cleer". The owner decided on the first name only, with no amount, no item and no surname. That is no more than the link check (public-lookup verifyLink) already tells anyone with the link. A closed, revoked, expired or unknown link, or a pay-code order, gets Cleer's general preview.
- *How*:
  - The `link-preview` function (public URL, GET only) looks the deal up by its code.
  - It takes the site's own index.html (kept for 5 minutes, with a built-in copy if the site can't be reached) and swaps in the description and og tags. So the same address still opens the app.
  - Web hosting sends `/a/<code>` to it with a 200 rewrite (`scripts/deploy-testing.sh hosting`, reading `linkPreviewUrl` from the backend outputs). Without that output the links keep the general preview.
- *Deploy order*: backend, then web, then hosting.

## Deals from WhatsApp voice notes (Svc-9, owner decision 10 Dec 2026)

- *What happens*:
  1. A seller with a connected WhatsApp sends Cleer a voice note, such as "Ngozi, a dress, twenty-five thousand, ready Saturday, her number is 0806…".
  2. Cleer replies "I heard: Ngozi · dress · ₦25,000 · ready Sat 19 Dec / Their number: 0806 ••• 2210 / Cleer fee ₦…, paid by Ngozi / Is that right?". The buttons are Yes, send to Ngozi · No, say it again · Type it instead.
  3. On yes the deal is made by the app's own createAgreement, the same as the typed chat flow. If the seller has several payout accounts, they pick one first.
  4. The deal is sent to the customer: "✅ Sent to Ngozi on WhatsApp. I’ll tell you here when they pay." The paid alert that follows is the existing seller alert.
- *What is heard and kept*:
  - Voxtral hears the Ogg/Opus note through Bedrock's Converse API, with no decoding. The same two-wording check as the app's mic applies, and a disagreement is shown as hard to hear.
  - Haiku reads the name, item, price, date and goods or service. Only what the seller said is kept.
  - The phone number is read locally and never sent to the model. Spaced numbers ("0806 123 2210") and numbers said digit by digit are removed first.
  - Anything missing is asked for. Nothing is made without a yes.
- *Sending it to the customer* (`deal-invite.ts`). This applies to the typed chat flow as well, which used to say "We’ve sent it to the buyer" when it hadn't:
  - Someone with a Cleer account is told in the app, as before.
  - Anyone else gets the approved WhatsApp template `WHATSAPP_DEAL_INVITE_TEMPLATE` (Utility): "Hi, {{1}} sent you a deal on Cleer for {{2}}. Cleer holds your payment safely until you have it. Open the deal: {{3}} Reply here if you have any questions." (Meta refuses a variable at the start or end.) On Termii it is `cleer_deal_invite`, submitted 2026-12-10, with numbered variables 1 seller, 2 item, 3 link.
  - Without a template, the customer gets a text, but only when real SMS is set up (`OTP_DELIVERY=aws`). Failing that, the seller is told to share the link.
  - There is a limit of 30 invites per seller per day. Only deals where the customer pays get an invite; a buyer's typed deal is shared by the buyer.
- *Switches*: `WHATSAPP_VOICE_DEALS_ENABLED=true` (off by default), and `WHATSAPP_DEAL_INVITE_TEMPLATE` (with `WHATSAPP_DEAL_INVITE_LANGUAGE` on Meta, default `en`) once the template is approved.
- *To check on testing with one real voice note*:
  - Termii documents no media shape. The parser reads the usual fields, and the webhook now logs `messageKeys`, which shows where Termii puts the file.
  - Media is fetched only from Meta's hosts, Termii's and S3. Any other host is refused and logged.
- *Not built*: "🔊 Tap to hear this in Yorùbá" (spoken replies), and the board's "₦10,000 for materials is on its way" (a staged job's first payment, which the existing alerts already cover).

## Fees and getting paid, checked against the code (10 Dec 2026)

- *Built here*:
  - **Cash-1**: all four ways of being paid are open and start where that deal starts.
    - At the door and after the buyer checks: a new deal.
    - Deposit first: the order set-up.
    - In stages: the staged quote.
    - "At the door" said "The buyer pays the rider when the item arrives", which is cash on delivery. Cleer doesn't do that. It now says the buyer pays first and their code at the handover releases the money 2 hours later, Cleer's cool-off.
  - **Fees-Deadlines**: the abroad check time, the window to report a problem after a release, and who pays the fee.
  - **Cash-4**: the board's title and note.
- *Proposals, built and switched off*: Fee-1, Fee-2 and Fee-3 (`RULES.proposals`). Turning one on is the owner's pricing decision. Fee-1's numbers (free under ₦5,000, 1.5% capped at ₦5,000, free payouts) are the board's examples, not adopted. Fee-2's "who pays after your free deals" is chosen when the deal is made, not at checkout.
- *Levels page perks (audit, 11 Dec 2026)*: the page lists only what Cleer does for each level: the buyer check time (24h; 12h for Gold and above) and the fee back (10% Silver, 25% Gold and above), read from the shared rules. The earlier chips "Lowest fees", "Account manager", "Same-day dispute decisions", "Priority support" and "Featured storefront" are not built, so they are not shown. Gold and Platinum also list "Priority support" (their chats come first in the staff queue) and their badge on the shop (the shop badge now shows the level the account really holds). Platinum has no perk beyond Gold except its badge until more is built. Not offered: faster dispute decisions for a level (a dispute has two sides and every complaint keeps the same timelines), lower fees, and an account manager (needs named staff).
- *Data use (11 Dec 2026)*: two emoji were taken off screens because on the web each emoji makes the phone download a large font: the wave in Ava's first message ("Hi, I’m Ava…") and the flag after "Made in Lagos". Share texts that are sent to WhatsApp or a bio keep theirs. The naira sign, ticks and stars are now drawn from a 3 KB font bundled with the app (`cleer_ui/assets/fonts/CleerSymbols`), so they look the same on every phone and nothing is fetched to draw them.
- *Cash-3, early payout: not offered (owner decision, 10 Dec 2026)*. A seller paid early could lose a dispute and never come back, leaving Cleer to fund the buyer's refund. Cleer pays a seller only after the buyer confirms or their check time ends. The page, its rules (`RULES.earlyPayout`, `CleerRules.earlyPayout*`), the status action and Gold's "Early payout" level perk were removed; Gold's proposed perk is now the lower fee alone.

## Pay via Cleer and the shop, checked against the code (10 Dec 2026)

- *Built here*:
  - **PayBtn-2**: the seller picks a mint, navy or small button. The code they copy carries the matching `data-theme` or `data-size`, and `web/button.js` draws mint.
  - **PayBtn-8**: a link's page now shows:
    - each new order that is paid and held, with the buyer's first name and area, where they came from, the item price and how they chose delivery, plus a "Send item" button;
    - "Where your sales came from · this month", counted in Lagos time, while the totals above stay all-time;
    - "Paused · buyers see “Out of stock”" when the switch is off. A buyer then sees "Out of stock"; a monthly retainer that is switched off still reads as closed.
  - **Trust-Public**: the public shop shows "Checked just now", because its figures are read live when the page opens.
  - **Biz-Autopilot**: the one-line intro and "Autopilot never releases money, changes your bank or answers a dispute."
- *Honest differences*:
  - **PayBtn-8**: the seller sees the buyer's area, not their street. The full address stays sealed on the server for the rider (`deliveryDropoff`). There is no "Send by" time, because Cleer sets no send deadline on link orders.
  - **Button label**: "Pay safely with Cleer" stays; the board says "Pay securely via Cleer".
  - **Trust-Public**: shows Rating where the board shows "98% on time". Cleer has no measured on-time figure, and buyer tags alone would overstate it.
  - **Biz-Autopilot**:
    - The pay reminder goes once, 2 hours after checkout opens, not at 6 and 24 hours.
    - "Book a courier when it's paid" still says Not yet, because booking spends money and needs the seller's parcel details first.
  - **Biz-Stock**: the stock list lives in the shop's Grow tab. Buyers waiting for an item are shown on tap.
  - **Store-Public, Store-Questions, Storefront, Biz-Books and PayBtn-5**: the remaining differences are sample names and figures.

## Come back, bring buyers and trust colours, checked against the code (10 Dec 2026)

- *Built here*: **Trust-Colours** now uses the board's wording for each band, kept to what the rules do:
  - **Excellent**: "Top of search. Higher limits. Buyers see a green seal." Search sorts by trust, pay codes have no per-buyer cap at 80+, and the pill shows a green seal.
  - **Good**: "Can open a shop, with higher limits on your pay codes." The shop needs trust 60 (`STORE_RULES.minTrust`). Payment links are open to everyone, so the board's "take payment links" is not used.
  - **Building**: "Smaller deals while you build history." Pay codes are capped lower at 40–59.
  - **At risk**: "Cleer checks your pay codes first, and buyers see a warning before they pay you." Cleer does not check every deal first, so the board's "Deals are checked by Cleer first" is narrowed.
- *Already built, now marked done*:
  - Back-2 to Back-5 (reorder, reminders with quiet hours and the daily cap, notification wording, levels).
  - Bring-2 and Bring-3 (tell my customers, in their language, and what they receive).
  - Trust-Everywhere (pill, seller card, profile ring, Home card, "New account" in grey).
- *Honest differences*:
  - **Back-2**: the buyer confirms the address and phone at checkout rather than "Same address and phone as last time". Cleer doesn't store a buyer's address for reuse; it is sealed per deal.
  - **Bring-2**: customer rows say how often they ordered. "Asked for a price in Nov" would need price questions kept per contact, which Cleer doesn't do.
  - The rest are sample names, dates and amounts.

## Activity, records and the last edge pages, checked against the code (10 Dec 2026)

- *Built here*:
  - **Activity-Detail**: an alert about a deal now shows when it happened and which deal, then rows for the deal (#code · the other side as first name and last initial), the amount and "Buyer checks by" while the check is running. The button reads "Open the deal".
  - **Statements-List**: Bought / Sold / All filter, and the totals read "You paid" and "Paid to you".
  - **Data-Privacy**: "Get a copy of my data" and "Pause or close my account".
  - **Alerts-Map**: seven alerts now carry the board's words (`docs/ALERTS-MAP.md`).
- *Already built, now marked done*:
  - Activity, Deal-Chat and Del-Choice (the buyer's delivery cap, "you cover the difference").
  - Trusted-Done, Edge-Language and Abroad-5-Proof.
- *Honest differences*:
  - **Activity-Detail**: there is no "Proof" row. The deal page shows the proof itself.
  - **Edge-Language**: the note says to tap Listen. "Hold the mic and ask Ava" is not on every screen.
  - **Alerts-Map**: "Your parcel has left Nigeria" and "held at customs" still need a carrier tracking feed.
  - **Abroad-5-Proof**: says "held safely" where the board says "held by Cleer".

## Agents and staff, checked against the code (10 Dec 2026)

- *Built here*: **Admin-Overview**:
  - The labels now match the board: "Paid volume", "New users", and "Names or selfies that need a person" on the ID queue.
  - Cleer revenue is shown as a share of paid volume ("2% of paid volume").
  - An "Updated …" time shows when the figures were read.
  - The page's English text moved into the console's strings.
- *Already built, now marked done*:
  - **Agent-2, Agent-3 and Agent-4**: the set-up steps with who does each, consent with what the agent can and can't do, and the rotating badge numbers.
  - **Guard-9-Staff**: waiting time, oldest first, seller trust, the four checks and the three decisions.
- *Honest differences*:
  - **Agent pages** say "the agent" and "the name and face" rather than "his". Agents are not all men.
  - **Agent-4**: says "ask Cleer from their own phone, in Help". Replying AGENT on WhatsApp reaches support, not agent checks.
  - **Agent-2**: shows no "minutes left" estimate.

## Staff: late dispute replies and the pay-code page (10 Dec 2026)

- **Admin-Overview**: the disputes row now says "2 with a reply overdue". These are open disputes still waiting for the other side after their reply time (`respondBy`, 48 hours). Lateness comes with time, not with a change to the dispute, so the count is made when the overview is read (`repliesOverdue`, `shared/overview-rollup.ts`). If the count fails, the row shows nothing rather than a wrong number.
- **Guard-9-Staff**: every word on the pay-code review page now comes from the console's strings.

## Send item: what happens after a courier is booked (from testing, 11 Dec 2026)

Found on testing.cleerpayments.com with the test courier: "Report a problem" had no visible send button on a phone, the page said "no live tracking" and stopped at "Pickup booked", and nothing showed what comes next.

- **Report a problem**:
  - The sheet's content was taller than the sheet and did not scroll, so the button was cut off. The choices now scroll and "Send report" stays in view, with a line saying a reason is needed while none is picked.
  - The reasons fit who is reporting. A seller whose parcel is not collected yet gets "Courier didn’t come", "Courier refused the parcel" and "Wrong pickup details". After pickup they get "Parcel is stuck or lost", "Damaged on the way" and "Buyer can’t be reached". A buyer keeps the reasons about what arrived.
- **What happens next** (`delivery/widgets/courier_steps.dart`): for a courier Cleer booked, both sides see six steps with the one happening now marked: courier booked, collected, on the way, delivered, the buyer checks, the seller is paid. Each step is worded for the reader and shows its time once done.
- **Your booking** (seller): the courier, the courier's booking number, where it is collected, where it is going, and the delivery money already paid.
- **Test courier**:
  - It was already moving on by itself every 10 minutes, but the page said "no live tracking". It now says what it is.
  - Either side can move it one step now (`practiceStep`). The step goes through the same path as a real courier's update, so the alerts and the buyer's check time behave as they will live.
  - The server offers the step only for the test courier, and the test courier cannot be booked in production.

## Deal page after a paid test deal: stale stages, "Paid to", photos, cut-off sheets (11 Dec 2026)

From a ₦4,500 test deal on testing.cleerpayments.com. The deal itself could not be opened from here (no access to the testing data), so each point was traced in the code.

- **Lag after an action**:
  - A delivery step re-read only the delivery page. The deal page, its timeline and the home lists waited for the server's change event, or up to a minute.
  - This device's own change now makes every open screen about that deal re-read at once (`dealTouched`, `live_sync_provider.dart`). It is called after delivery steps, dispute steps and a release.
  - The deal's timeline was only ever added to by live events, so a missed event left it on an old stage. It now re-reads like the deal does.
- **Stages that had passed still showing** (deal page timeline):
  - "Confirm item received" said "Waiting on you" at every stage, including before anything was sent and after release. It now says so only while it is the current step.
  - The third step said "On its way" as soon as the deal was paid. Until a delivery is booked it now says who sends it.
- **"Paid to" was blank for the buyer**:
  - Only the seller can read their payout account, so the buyer's row had nothing to show.
  - The server now gives both sides the bank, the name on the account and the last four digits (`agreementContext.payee`). The full number never leaves the server.
  - When the seller has not added a bank, the row says so. The release sheet shows the same account to the buyer before they release.
- **Photos**:
  - Every redraw asked the server for each photo's link again, so photos flashed empty. The link is now kept for four of its five minutes, and each thumbnail asks once.
  - A photo that fails to load shows a broken-picture mark. Tapping a photo opens it large.
  - "Report a problem" shows the photos added, each removable, and says "2 photos added" instead of "2 photo(s) added".
- **Sheets with a cut-off button**:
  - The shared sheet is never taller than three quarters of the screen. Sixteen sheets had content that did not scroll, so on a short phone their last button could fall off: release money, rate, report a shop, remove a bank, decline, the limit notice, close account, sign in and others.
  - They now scroll inside the sheet (`CustomBottomSheet.scrollable`).

## Service notices (added 11 Dec 2026, not in the design)

The design has no board for this. It was added because in Nigeria the things customers worry about most are often
outside Cleer: a bank's transfers arriving late, the banks' payout network being down, SMS codes arriving late, or
couriers not moving. Without a notice, every affected customer writes to support, and some pay twice.

- Staff console: **Service notices** in the Today group (`apps/cleer_admin/lib/ui/pages/notices_page.dart`). All staff
  can see what customers are being told; Supervisors and Super admins post and end notices (`team.manage`, needs a
  reason and is written to the audit log).
- Customer app: an amber card at the top of Home (`service_notice_banner.dart`). Read when Home opens and every
  15 minutes after (`CleerRules.noticeRecheck`); the person can close it.
- Rules (`RULES.serviceNotices`, `shared/service-notice.ts`): at most 2 showing at once, a notice always ends by
  itself (6 hours by default, 72 at most), and it can never carry a link, a phone number or an account number.
- Design work still to do: a board for the Home card and one for the staff page.

Also noted: the staff console shows **Pay codes** and **Risk & links** only to roles with `risk.manage`
(Super admin and Risk analyst). A Supervisor does not see them unless given temporary access in
*My access & security*. This is by design in `shared/admin-permissions.ts`, not a missing screen.

## Deal page: chat, and the first-deal guide (12 Dec 2026, owner decisions)

- **Chat icon removed from the top bar.** Its green dot was always on, whether or not there was a message. Chat is
  opened from its row on the page.
- **New messages show on the chat row** (not in the design): "2 new messages from Adeola", the latest message and a
  count, and the row moves to the top of the page until the chat is opened. What has been read is kept on the phone
  (`chat_seen.dart`), so a second phone counts messages as new until the chat is opened there too.
- **First-2-Guide is retired.** The separate step-by-step page and its "Your first deal · step 2 of 5" row on the deal
  page repeated the "Where the money is" strip and the action cards. A first-timer is now guided inside the three
  steps of making a deal (`FirstDealHintCard`): one short card per step, with different words for buyer and seller.
  "First deal done" stays.
- Not done: a chat message sends the other person no alert or push; they see it when they open the deal.

## Picking the other person from contacts (12 Dec 2026, not in the design)

- The "who are you paying" field and the optional "their phone number" field on a new deal have a contacts button.
  It opens the phone's own picker: one contact is chosen and only that one reaches the app. No contacts permission.
- Works in the installed app (Android, iPhone) and in Chrome on Android. Safari on iPhone does not give websites a
  contact picker, so the button is not shown there; a number pasted in any usual form is now accepted instead.
- Design work still to do: the button on those two fields.

## Bank account page: remove, and a main bank (12 Dec 2026)

- The empty blue square on each bank card was a leftover placeholder with no purpose. It is gone.
- **Remove** was built (with its "move open deals first" sheet and server rule) but hidden. It now shows.
- **Main bank** (not in the design): each ordinary deal asks which bank to pay, but sales from a seller's links,
  shop and pay code were paid into whichever bank was added last, with nothing on screen saying so. The page now
  marks that bank "Main" and offers "Make main" on the others (`setMainPayoutAccount`, the `MainPayout` record).
  A bank added later no longer takes over once a choice is made. Shown only with two or more banks.
- Design work still to do: the card's actions and the "Main" mark.

## Accepting a pay-to-a-bank-account deal (added 12 Dec 2026, not in the design)

The design has no board for the seller's side of a bank-account deal. Before, the seller was offered a free choice of
payout bank and the server then refused anything but the account the buyer named, on a full-page "Try again".

- The accept page now shows the named account (bank, last four digits, the name the buyer checked) in place of the
  bank picker (`NamedPayoutCard`). A seller who has it saved gets it chosen; one who has not adds it there.
- The server read is `namedPayout` (`shared/cancel.ts`). It never returns the full number, and a deal locked to a
  phone number names the account only to that number.
- Any refused acceptance now returns to the form with the reason on it (`AcceptAgreementState.problem`). Only a
  link that is expired, used or locked stays a full page.
- Design work still to do: a board for this card and for the refusal box.


## Delivery on a deal going abroad, and the seller's courier offer (from testing)

Reported on a deal a seller made by request: "Offer courier does nothing", and the buyer's address was refused with
"Choose the country it is going to".

- The deal was marked "Shipped abroad", but the deal page never received where the goods were going
  (`goodsDestination` came with the invite preview only). So the buyer got the Nigerian address form on a deal the
  server knew was going abroad, and the seller's delivery choice opened without the DHL, UPS or FedEx option. The
  server now sends it with the rest of the deal's details and the page uses it.
- The buyer's card says "Add your address abroad" and names what happens next; the seller sees "Going abroad:
  waiting for the buyer's address" until it is in. Honest deviation: the flows design has no board for these two
  cards; they reuse the existing information card.
- "Offer courier delivery" (a Nigerian pickup address and a courier inside Nigeria) is not shown on a deal going
  abroad, and the server refuses it there with a plain reason. One rule decides both
  (`courierOfferRefusal`, `shared/delivery-rules.ts`), the same as while making a deal.
- The seller's offer is now saved by the sheet itself, which stays open until the server answers and shows a refusal
  next to what was typed. Before, the page behind the sheet did the saving, and when that page was rebuilt while the
  sheet was open the save never ran and nothing was said.
- The deal page no longer swaps to a full-page spinner each time the deal is re-read; it keeps showing the deal and
  the new details replace the old.
- A saved pickup address that loads after the seller began typing no longer hides what they typed.
