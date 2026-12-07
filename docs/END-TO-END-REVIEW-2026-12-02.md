# End-to-end review of Cleer: 2 December 2026

Scope: customer app, staff console and backend, tested against testing.cleerpayments.com only. Nothing was deployed and nothing was committed; every fix described here is in the local working tree.

## The short answer

| Your question | Answer |
|---|---|
| Is the design good and free of bugs? | The look is sound and on-brand. It was not free of bugs: 245 faults were confirmed, 44 of them serious (money going the wrong way, steps that could not be finished, pages that never load). |
| Dead code or links that do not work? | Yes. One public page is a dead end, one page spins for ever, one route was unreachable, about 3,700 lines are unused. Fixed where the answer was clear; two unused prototype folders are left for you to decide. |
| Unit testing | All suites pass. After the fixes there are 1,275 automated tests (was 1,010). |
| Integration testing | 85 of 93 live checks pass on testing. The 8 failures are explained below; one is a real fault on the deployed site, already fixed locally. |
| Regression testing | Every suite was rerun after the fixes and again after the colour change. All pass. |
| QA of every step | 33 signed-out addresses and 91 signed-in pages opened in a browser on testing as a buyer and a seller. Not done: real phone sign-up, a completed bank transfer, the staff console in a browser. |
| UI/UX | Colour and layout score well on most screens. Wording is the weakest point everywhere. Five screens are overloaded. |
| Is colour too much anywhere? | Mostly no. The app had 817 hard-coded colours in 155 shades; these are now on one palette. The shop page's coloured chips and product tiles and the staff dashboard are the places that still use colour without meaning. |
| Easy for non-technical people? | Not yet. "Escrow", "payout", "release", "dispute", NIN, BVN and CAC appear before they are explained, one thing has four names, and several sentences are long. Twenty concrete rewrites are listed. |
| Too much information on a page? | Yes on five: agreement details, profile, the seller's shop page, mark-as-shipped (bus), and the abroad sign-up step. |
| Does the app support the business fully? | Not yet. Seven gaps block a launch to real customers (list below), and three money rules need your decision because Cleer currently pays costs it should not. |

## What was run, and the results

| Check | Before fixes | After fixes |
|---|---|---|
| Backend tests | 634 pass | 782 pass |
| Customer app tests | 294 pass | 380 pass |
| Staff console tests | 34 pass | 45 pass |
| Shared packages | 29 pass | 49 pass |
| Web reference and script tests | 19 pass | 19 pass |
| Backend type check, app analyzers | no errors | no errors |
| Outside smoke test on testing | 13 of 13 | not rerun (nothing deployed) |

### Live journeys on testing (deployed code, before the fixes)

| Journey | Result | Note |
|---|---|---|
| core | 28 of 28 | |
| shop | 2 of 2 | |
| rider payments | 9 of 9 | |
| support tools | 7 of 7 | |
| proof files | 4 of 4 | |
| delivery | 13 of 14 | Real fault: on the rider's page the "Accept job" button does nothing, because two elements share one id. Fixed locally, not deployed. |
| delivery fee | 18 of 19 | Test script is out of date: staff actions now ask for the password and authenticator code again. |
| payout name | 2 of 5 | Same cause as above. |
| courier sandbox | 2 of 3 | The courier partner's test service returned no price. Outside Cleer. |
| identity | 0 of 2 | The one test NIN the identity sandbox accepts is already claimed by an existing testing account, so no second account can verify. This is the same sandbox that returns "John Doe" for everyone. |

### Browser walk on testing

- Signed out: 33 addresses. All loaded. Faults: `/p/<name>/<item>` for a dead payment link shows one line of text and no way out; policy pages opened directly have no back or home button; the first screen's "Create an account" button was invisible in the capture because its fill is a picture with no colour underneath (fixed).
- Signed in as buyer (48 pages) and seller (43 pages): all opened. Faults: Signed-in devices spins for ever; reloading the trusted-person page throws you to Home; all three notification channels read "This channel is not available yet"; Ava's floating button sits on top of "Add listing" and other bottom buttons; one unreadable record makes the whole agreements list fail and Home then says "check your internet connection".
- Not walked: paying to funded with a real transfer, the staff console in a browser, real phone sign-up, native phone features.

## What was fixed

196 findings went to 13 fix lanes. Each lane was then checked by an independent reviewer against the original code, and the reviewer's objections were corrected.

| Result | Count |
|---|---|
| Fixed | 114 |
| Partly fixed (the fault a customer hits is gone; a follow-up remains) | 45 |
| Left for your decision | 12 in these lanes, 62 in all |
| Needs a database change | 2 |
| Too large for this pass | 2 |

81 of the fixes change backend code, so they only take effect after a backend deploy. Deploy the backend before the web app.

Serious faults fixed:

- A failed fingerprint locked the user out, even with the right password.
- A paused account could never be resumed.
- Agreement details always said "Paid · funds held", including for unpaid and cancelled deals.
- A buyer tapping Accept on a seller's unanswered cancel request paid the seller in full.
- Closing the optional-note box on a dispute counted as accepting the refund.
- A slow bank transfer made the app issue a second account number, inviting a double payment.
- Card payment on the web had no way forward if the pop-up was blocked.
- The rider's "Accept job" button did nothing.
- A buyer's extra delivery payment could end up with the seller after a rebooking.
- Creating a shop with City blank failed while the app said it worked.
- Monthly statements were always empty.
- Referral withdrawals refused most users; a failed one emptied the balance.
- One user's statements stayed on screen for the next person to sign in on the same phone.
- Staff replies to support chats were never seen by the customer.
- Approved two-person requests could not be carried out by Finance or Risk staff.
- Staff "Try the payout again" put the payout back on hold without trying; held milestone payouts could not be released at all.
- A dispute decided after one milestone was paid could never pay out.
- Business verification could not be submitted in Igbo, Hausa or Yoruba.
- Several lists (disputes queue, deal history, milestones, bank accounts, support threads) silently lost rows as the tables grew.

Serious faults only partly fixed, and what remains:

- **Pay-to-bank-account deals (42):** the seller can no longer silently swap the bank account. Showing the named bank on the link needs a database field.
- **Location on the delivery map (71):** the map no longer plots the buyer's or seller's own position as the parcel. Their coordinates are still readable through the API until the database rules change.
- **Stuck payouts and refunds (168, 171):** safer handling and staff alerts are in. A two-person staff action to settle a stuck row, and a check with Flutterwave by reference, are still needed before real money.
- **Lists that scan whole tables (182, 183):** rows no longer go missing, but the lists get slower as data grows until indexes are added.
- **Bank account name check in the app (126):** now uses the same rule as the payout check, but against the profile name, not the verified legal name.
- **Trusted person on service deals (53)** and **referral payout recovery (114):** the harmful behaviour is gone; a proper screen and a scheduled recheck remain.

### Colour

Done as you asked:

- Every hard-coded colour in the customer app (817 across 61 files) now uses a named palette colour. 688 were exact matches. 86 one-off shades were moved to the nearest palette colour. Raw colours left in the customer app: none.
- The stray Material green on the WhatsApp screen and an off-brand red on staff sign-in now use the palette.
- The main button now has its brand colour underneath its picture, so it can never appear see-through.
- Disabled buttons use darker text so they can be read in sunlight.
- The staff dashboard's four chart colours are unchanged; they are data series, not decoration.

What this did not change, and my recommendation: the main button is mint on some steps and navy on others. Pick one rule (I suggest navy for the main action everywhere, mint only for "money is safe / done" confirmations) and I will apply it. I held back because it changes the look of about 150 buttons and departs from the prototype you asked me to match.

### Dead code

Removed or repaired where nothing used it. Left for you, because they are large and were kept on purpose earlier: `ui/storefront/proto/` (the sample "Tunde's Gadgets" shop, used only by tests) and `ui/agreements/report_issue/`. The design review's worst-scoring screens (the Grow tab set) come from that unused prototype folder, so customers do not see them.

## Launch blockers and business gaps

Seven gaps would stop a launch to real customers:

1. Account limits are lifetime totals with no reset: a person stops for good at ₦1m, a business at ₦20m.
2. Money-critical reminders do not reach web or abroad buyers, yet auto-release is final. All three notification channels show as unavailable on testing.
3. Underpaid, late or unmatched bank transfers cannot be refunded through the product.
4. No record is kept that a customer accepted the terms or privacy policy.
5. Customer data export is promised within 72 hours but staff cannot do it; "delete my data" deletes nothing.
6. Identity checks run on a sandbox that returns one fixed person. No live provider is switched on.
7. Policies and help text promise OPay, cards and 24-hour refunds that the product does not deliver.

Three money rules where Cleer currently pays, against your rule that it absorbs no fee:

- Bank transfer and USSD charge the buyer exactly the deal amount; only card adds the buyer's share of the 2% fee.
- The cost of each payout transfer is charged to nobody.
- Refunds for seller fault are paid by Cleer first and recovered only if a later payout is large enough.

Full list:

| # | Gap | Effect | Suggested step |
|---|---|---|---|
| 227 | Milestone payout on hold cannot be released by staff (service providers stuck) - BLOCKS LAUNCH | The sweeper puts the whole agreement on payoutHold, but milestone agreements are never in PROCESSING_RELEASE while milestones pay out. Both staff actions refuse anything that is not PROCESSING_RELEASE, and the console hides all three payout | Let payout.retry / payout.acceptName / payout.changeDestination work when the agreement has a milestone in PROCESSING_RELEASE (count failed attempts per milestone), and show the controls in the consol |
| 228 | Underpaid, late or unmatched bank transfers cannot be refunded through the product - BLOCKS LAUNCH | The buyer is told 'Cleer will refund what you paid' and staff get a case saying 'refund it in full', but no staff action can do it. refund.issue rejects AWAITING_FUNDING, and for a cancelled agreement process-refund looks for a SUCCESSFUL T | Add a staff action 'refund.rejectedCharge' (two-person) that takes the charge id from the FUNDING-REJECTED case, verifies it with the provider, creates a Refund row and calls the refund API; show it o |
| 229 | Inspection reminders do not reach web or abroad buyers by default, yet auto-release is final - BLOCKS LAUNCH | Reminders are only Activity rows sent through the notification dispatcher. Defaults are push on, email off, SMS off, WhatsApp only if the customer linked a number. On web, push is skipped entirely so no device token is ever stored. A web bu | Treat money-critical notices (inspection reminders, dispute response, payout hold, refund) as transactional: always send by SMS inside Nigeria and by email/WhatsApp for abroad accounts regardless of m |
| 230 | Chargebacks and provider payment disputes are not handled at all - BLOCKS LAUNCH if cards are switched on, follow soon otherwise | The webhook only handles charge.completed, transfer.disburse and refund events; any chargeback/dispute event is ignored. 'CHARGEBACK' exists only as an enum value and a risk weight: nothing ever creates such a case, nothing freezes the agre | Handle the provider's chargeback/dispute events: set payoutHold on the agreement, open a CHARGEBACK case with the evidence pack (delivery proof, handover code, chat), and add a seller debt record when |
| 231 | Account limits are lifetime caps with no reset and no tier above N20m - BLOCKS LAUNCH for shops and regular users | Limits are total volume ever, counted on both buying and selling, and never reset. An ID-verified individual is blocked for good after N1,000,000 in total unless they register a business; a registered business is blocked for good after N20, | Agree limits with the partner bank/counsel as daily or monthly and per-transaction caps by tier, add a reviewed staff override for high-volume businesses, and make the message name the correct next st |
| 232 | Cleer earns nothing and pays several costs itself, against the 'Cleer absorbs no fee' rule - decide before launch | Cleer's own service rate is 0, so revenue per deal is zero and the staff dashboard 'revenue' tile will read N0. Meanwhile Cleer funds: 10-25% cashback on the gateway fee, N1,000 referral plus N500 friend discount, win-back and exit-offer de | Set a real Cleer service rate (or a margin inside the 2%), deduct the provider's transfer charge from the payee, cap or fund promos from a tracked budget, and show promo and transfer costs on the fina |
| 233 | A refused reward withdrawal empties the balance and stays pending for ever - should follow soon | The balance is set to zero before the transfer. A clear refusal is thrown into the same catch block as a timeout, so the withdrawal is left PENDING with 'awaiting provider confirmation'. No webhook will ever arrive for a transfer that was n | Use isDefiniteFailure as process-payouts does and call settleWithdrawal(false) on a clear refusal; include pending ReferralWithdrawal rows in reconcile-ledger and give staff a retry/restore action. |
| 234 | Customer data export (NDPA) is promised in 72 hours but staff cannot fulfil it from the console - BLOCKS LAUNCH (data protection) | The backend action dataExport.fulfil exists but no console page calls it (it appears only in the labels list), and the exceptions page can only mark the case resolved. Nothing emails the file; the action just returns a link 'for staff to se | Add a 'Send data' button on the DATA_EXPORT case that runs the action and emails the customer directly; include chats, refunds, payouts and all disputes; serve the file through a short-lived link gene |
| 235 | 'Close account & delete data' deletes nothing - follow soon (data protection) | Closing only sets accountStatus to CLOSED, signs the user out and disables the login. Selfie, identity records, payout bank details, device token, chats and phone number all stay, and there is no retention period or later clean-up job anywh | Define with counsel what is kept and for how long; on close, remove or anonymise selfie, device token, contact details and non-required records, and add a scheduled retention job. Until then change th |
| 236 | No record that a customer accepted the terms or privacy policy - BLOCKS LAUNCH (regulatory) | Acceptance is a passive line of text ('By creating an account you agree to Cleer's Terms and Privacy policy') on one sign-up screen. Nothing is stored: there is no accepted-at time, no terms version and no consent record on the User, and th | Give each policy a version, store acceptedTermsVersion/acceptedAt (and privacy version) on the User from the server at sign-up on every sign-up path, and ask for re-acceptance when the version changes |
| 237 | Policies and help text promise OPay, cards, 24-hour refunds and custody 'by Cleer' that the product or the money-flow brief do not support - BLOCKS LAUNCH (wording) | Text says pay 'by card, bank transfer, USSD or OPay', but OPay is commented out of the chooser ('issues with refund') and cards are off unless a flag is set, so only USSD and bank transfer show. Refunds are promised 'within 24h' for transfe | Build the method list and refund wording from the live payment capabilities, remove OPay and fixed refund times until confirmed with Flutterwave, and have counsel approve the custody sentence. |
| 238 | A relative abroad cannot pay unless they hold a Nigerian bank account - follow soon (diaspora is a named customer group) | Cards (including international cards) are off by default, so the only ways to pay are a naira bank transfer or USSD, both of which need a Nigerian bank account and, for USSD, a Nigerian SIM. Sign-up itself also requires NIN or BVN and a N50 | Decide the diaspora payment rail (international cards with a chargeback process, or a remittance partner) before marketing to buyers abroad, and hide USSD for abroad accounts. |
| 239 | Partial refunds exist only as a 10-90% dispute split; no fixed-amount refund and nothing after release - follow soon | Staff refund is all-or-nothing by fee policy. The only partial outcome is a dispute decision as a whole percentage clamped to 10-90% of the item price, so 'N3,500 back' or '5% back' cannot be entered, and a partial refund needs an open disp | Allow a naira amount (validated against the item price) for split decisions and staff refunds, and add a post-release claim path that records a seller debt recovered from later payouts. |
| 240 | Finance has no daily report, no export and only a partial reconciliation - follow soon | The daily job only looks at payouts/refunds from the last three days (plus pending ones) and compares them per agreement with the verified charge. It never compares total customer money held with the provider balance or settlement statement | Add a daily finance summary (collections, payouts, refunds, held balance, fees, promos, open debts) stored per day with CSV export, and a check of total held liabilities against the provider balance A |
| 241 | Identity checks default to a mock provider; no real provider is chosen - BLOCKS LAUNCH | Unless IDENTITY_PROVIDER is set, the backend uses a mock that says every NIN belongs to 'TUNDE BAKARE' with a passing face match; in the live environment the mock throws, so nobody could verify and every account would stay below N10,000. On | Sign and configure the identity provider (the Dojah adapter is present), make deploy fail when the live environment has none, and agree the AML screening and reporting process with the partner bank. |
| 242 | Overdue dispute responses stop being escalated once there are more than 500 disputes | The escalation uses a filtered table scan with limit 500 and no paging. The limit applies before the filter, so only the first 500 dispute rows scanned are ever considered. Once the table is larger, disputes outside that slice never move to | Use listAll with nextToken (or an index on stage + respondBy) as flagOverdueDecisions does. |
| 243 | Staff audit trail shows an arbitrary 300 entries, not the latest, with no date filter or export - follow soon | Without a staff filter the view does an unsorted scan capped at 300 rows, so after the first few hundred actions the page shows a random old subset rather than the most recent activity. There is no date range, no paging and no export, so th | Query by a date-sorted index (newest first) with paging and a date range, and add a CSV export under the audit.read permission. |
| 244 | Wallet is switched off everywhere; leftover wallet code would crash if the switch were flipped - optional | Today the route shows a coming-soon page and the backend returns 'Wallet isn't available yet', which is correct for an unlicensed wallet. The remaining wallet screen, provider and ledger model are unused; if kWalletEnabled were set to true, | Leave off for launch; either remove the unused wallet screen/provider or keep them behind one server-driven flag so app and backend cannot disagree. |
## Decisions that are yours

These were confirmed but not changed, because the right answer is a business choice. Most serious first.

| # | Severity | Area | What is wrong | Decision needed |
|---|---|---|---|---|
| 2 | high | auth | "Account paused. Log in any time to resume" is false: nothing ever resumes the account | Call accountAction('resume') after a successful sign-in when the profile's accountStatus is PAUSED (or do it server-side on getOrCreateUserProfile), and show a "Welcome back" confirmation. |
| 56 | high | payments-fees | Bank transfer and USSD never charge the buyer's fee share; only card does | Confirmed still present: limit-guard pins bank transfer and USSD to exactly the deal amount, the app sends the bare amount, and only hosted card adds the buyer's fee share. Not changed, because the right amount depends on something the code cannot show: whethe |
| 57 | high | payments-fees | Payout transfer cost is charged to nobody | Not changed. The fault is real: the transfer is sent for the seller's net amount and the provider's per-transfer charge is taken from nobody. Fixing it means choosing who pays that cost (seller, buyer, or folded into the fee) and at what amount, and the real t |
| 59 | high | payments-fees | Seller-fault refunds are fronted by Cleer and often never recovered | Confirmed still present: applyFeeRecoveries (amplify/functions/shared/cancel.ts) takes a debt whole or not at all, and nothing collects or escalates a debt when the seller has no later payout large enough. Not changed. A fix needs owner decisions: how much of  |
| 86 | high | disputes-cancel | Service deals are auto-paid to the seller a day after the due date with no proof, before the buyer's non-delivery cancel date | Do not start the release window for a service from the date alone. Require the seller to mark the work done (or the buyer to confirm) before READY_FOR_RELEASE; otherwise leave the deal IN_PROGRESS so the non-delivery cancel becomes available at deliverBy + 48h |
| 127 | high | profile-security | Exit offer gives any account a fee-free deal up to N1,000,000 that Cleer pays for | Not changed in the backend: who funds the exit offer, its N1,000,000 cap, and who is eligible are owner decisions. Decision needed: keep the offer or not; if kept, the cap, whether a completed deal is required, and whether the 'slow payouts' reason should gran |
| 177 | high | backend-money | Milestones are paid on the calendar date plus 72 hours of buyer silence, with no action by the seller, and the buyer is not warned | Start the 72-hour clock only when the seller marks the milestone ready (store a readyAt set by that action). When the date passes without that, remind both sides instead of advancing. If automatic advance is intended, say so plainly in the buyer's message with |
| 8 | medium | auth | Sign-up from abroad promises six steps but the ID, bank check and device steps are never reached | Not rewired. Which steps an abroad sign-up must pass (ID, the N50 bank check, device lock) and in what order is a product decision, and the built order cannot work as designed: the ID step compares against the account name, which is only entered on the later p |
| 17 | medium | identity | Levels screen promises perks that no backend code delivers | Remove the five undelivered perks from the cards, or build them. Until then list only what the server does: cashback rate and the 12-hour release window. |
| 22 | medium | identity | A name that differs from the sign-up name sends the customer to a 24-hour manual review without telling them why | When the face match passes, show the ID name and let the user confirm it as their Cleer name instead of queueing a review, or relax the match (prefix and short forms, one matching surname plus one given name). If review stays, tell the user it is a name differ |
| 29 | medium | home-activity | Activity generator blames the wrong person: 'You cancelled' and 'You confirmed receipt' sent after seller cancels, disputes and auto-release | Branch on cancelReason / statusReason / lastUpdatedBy (compare lastUpdatedBy with senderId and recipientId) before choosing the text. Use neutral wording ('This agreement was cancelled', 'Release started') when the actor is not the person being told, and skip  |
| 31 | medium | home-activity | Home 'Needs your action' rows tell sellers to pay | Choose the heading and sub-line from the same conditions the provider uses (accept, pay, package/dispatch, acknowledge delivery details, mark work done, approve milestone, confirm receipt), with the user's role, instead of defaulting to payment wording. |
| 49 | medium | agreements | Create flow promises 72 hours to review remote work; one-time service deals auto-release after 24 hours | Show the window that applies to the chosen release type (24 hours for one-time, 72 hours per stage for milestones), ideally from a value the server supplies, or change the server window to match the promise. |
| 50 | medium | agreements | "Continue to Payment" on Send funds and the bank deal screen takes no payment | Rename both buttons (for example "Create and share"), reword the bank deal review to "You'll pay once they accept; they have 48 hours", and show the payment fee and total on that review as the main flow does. |
| 58 | medium | payments-fees | Full refunds for sold-out, late booking and late retainer payments leave the fee with Cleer | Confirmed still present: RETAINER_EXPIRED, BOOKING_EXPIRED, STOCK_UNAVAILABLE, NOT_ACCEPTED and SELLER_DECLINED all refund the buyer in full with nothing recovered, so the processor fee stays with Cleer. This is a written refund policy in rules.ts, not a calcu |
| 63 | medium | payments-fees | ₦50 bank check costs Cleer two provider fees each time | Confirmed still present: every credit to the bank check account (matched, mismatched, wrong amount, expired, unknown or missing reference, ID not verified) is sent back in full, so Cleer bears the collection fee and the outgoing transfer fee each time. An exis |
| 65 | medium | payments-fees | Fee-free promo is used up when a deal is created, not when it is paid | Reserve the promo on create but only consume it when the deal is funded, and release it on unpaid cancel. Apply it when a buyer joins a seller-created deal. Decide a lower cap for promo deals. |
| 68 | medium | payments-fees | International cards are charged the same flat 2% as local payments | Not changed. The only fix is to change fee rates and who carries the cost, both owner decisions, and the real Flutterwave tariff is not in the repo. Hosted cards are off unless FLW_HOSTED_CARDS_ENABLED=true, so nobody can reach this on the default deployment.  |
| 74 | medium | delivery | Courier-delivered orders do not auto-release at the end of the check window, although both sides are told they will | Decide the rule and make code and words agree: either treat a COURIER_API DELIVERED event from a Cleer-booked courier as strong proof for auto-release, or change the seller and buyer wording for courier deliveries to say Cleer reviews the delivery proof if the |
| 78 | medium | delivery | Buyer is given a handover code on Cleer-booked courier deliveries that nobody can use, and cannot confirm receipt until the courier reports | For Cleer-booked couriers that do not take a code, do not create or text a handover code and hide the code card. Show "I received it" for courier deliveries once the parcel is picked up, with the same confirm sheet. |
| 87 | medium | disputes-cancel | Shop and payment-link buyers lose 5 Trust Score points for abandoning an unpaid checkout, and are told the other party accepted | Apply the penalty only when a person actually accepted the deal (not storefrontListingId or paymentLinkId pre-acceptance) and decide deliberately whether a buyer backing out of an unpaid shop checkout should ever be penalised. Keep cancel and expiry consistent |
| 90 | medium | disputes-cancel | Cleer guarantee page promises repayment up to ₦2,000,000 per deal with nothing behind it | Decide whether the guarantee is a real product. If yes, build the claim record, review step and funding. If not, remove the page or reword it to what escrow actually does (money stays locked until Cleer decides a dispute). |
| 102 | medium | storefront | Find a product only looks at the first 20 shops in a city | Search listings by a product index (or a search table keyed by city and cell) instead of walking shops, or at least filter status LIVE in the query and page until enough matches are found. |
| 128 | medium | profile-security | Close account sheet promises offers the backend does not deliver | Make the wording match what happens (one fee-free transaction). For slow and dispute, either create a real support case with the reason attached or reword to "Chat with support". Call `contactSupport` so the survey is recorded. |
| 133 | medium | profile-security | Fees page states a 24-hour hold on a new payout bank that is not applied | Set firstPayoutHoldUntil server-side when a payout destination is created for a user who already has one or has been paid before, or remove the row from the page. |
| 136 | medium | profile-security | Privacy switches for offers, analytics and delivery location are saved but never used | Check privacyOffers in the promo and marketing senders (win-back, shop reminders, referral news) and honour the other two where they apply, or remove the switches that do nothing. |
| 138 | medium | profile-security | "Close account · delete data" only jumps to Profile, and closing deletes nothing | Open the exit survey sheet directly from this row. Either add a deletion or anonymisation job for closed accounts or change the text to say what really happens. |
| 150 | medium | support | Phone numbers, account numbers and transfer references are erased from support messages before staff see them | Store the customer's message as typed (staff views already redact by permission) and apply redaction only to the copy sent to the model. |
| 179 | medium | backend-money | Seller is told to fix a bank name mismatch in their profile, but that does not free the payout | When a seller saves a new verified payout account, repoint their agreements held for NAME_MISMATCH to it and clear the hold (the sweep re-checks the name anyway). Or change the message to say Cleer support will finish the change. |
| 189 | medium | data-layer | A seller can delete a bank account that active agreements pay out to | Move deletion behind a server action that refuses (with a plain sentence) while any non-closed agreement uses the account, or lets the seller move those agreements to another of their accounts first. |
| 26 | low | identity | Profile shows "sending, receiving and accepting are paused until you verify" to phone-level users who can still transact | Use the Home condition on Profile too, and below the limit show the softer "Verify your NIN to raise your limit" line that AccountLimitCard already uses. |
| 80 | low | delivery | Cancel dialog says the buyer will be notified, but nothing is sent | Call notifyBuyer(c, 'Delivery cancelled', …) in cancel (and tell the seller when the buyer-side orderer cancels), and set the event source from who is acting. |
| 81 | low | delivery | "Rider is at your door" card is shown to the seller and before the rider can act; its button can open a "link no longer active" screen | Show the card only to the buyer and only when the shipment is PICKED_UP or later (or BOOKED), and change the heading to something true before arrival, such as "Show the rider your payment is secured". |
| 82 | low | delivery | Rider page shows a referral-style production address, a fixed "Live ETA" line, and never shows a pickup address | Show "Delivery <ref>" instead of a made-up address, remove or reword the ETA line, and add a pickup address field to the rider form (or use the seller's saved pickup) so the rider's "To pickup" step has somewhere to go. |
| 108 | low | storefront | Grow tab says Videos and Questions are 'Coming soon' though both are live; bundles and boost are built on the backend with no way in | Take Videos and Questions off the coming-soon list and link to where they are. Either add an entry point for bundles and boost or leave their backend actions out until the screens ship. |
| 120 | low | business-growth | Look-around users tap 'Business tools' and are bounced back to Profile; about 3,800 lines of demo screens are unreachable | No change. Look-around mode cannot be entered at present (see finding 7), so the Business tools bounce cannot happen to a user. The demo tool screens (about 2,970 lines plus sample parts of tools_data.dart) are still used by widget tests. Decision needed with  |
| 125 | low | business-growth | Referral copy does not match what happens: '₦500 off' is a later bonus, and 'friends joined' leaves out friends who already earned | Change the share text to say what happens ('you get ₦500 after your first deal of ₦10,000 or more'), or apply a real ₦500 fee credit. Count every referral that is not INVITED or REJECTED as joined. |
| 139 | low | profile-security | Account and security screen is unreachable; its photo upload error is swallowed | No change. Whether Profile gets a row for the Account and security screen (photo upload, personal details, email) or the screen is deleted is a design decision; Profile is built to match the prototype one for one. I left the swallowed upload error alone becaus |
| 153 | low | support | Chat says "Online · human agent" and "reply within a few minutes" when the request is only queued | Show a "Waiting for the team" state for WAITING_HUMAN and the agent header only once a staff message arrives; make the wait text honest about hours; mention the 24-hour hold on new payout accounts. |
| 164 | low | admin | Placeholder names, unlinked duplicate sign-ups and no staff action for an unfinished sign-up (the known oddity) | Treat the placeholder as "no name" in maskUser too. In the directory, group or flag rows sharing a phone number and mark the confirmed one. Add a "Resend sign-up code" action and allow a support case (or note) against an unfinished sign-up. |
| 167 | low | admin | Suspend dialog promises the customer is told, but nothing is sent | Send an SMS or email on suspension (an in-app record alone cannot be seen by a signed-out user) and an activity record on store suspension, or change the wording to say staff must contact the customer. |
| 196 | low | dead-code-links | Guest 'look around' mode has no entry point, and /preview is not actually public | Intent is contradictory, so I did not re-enable or delete guest mode. docs/HANDOFF.md says 'Skip -> /preview -> shell in guest mode' and commit 268aa92d added the 'Look around without an account' button; but uncommitted work made before this review removed '/p |
| 197 | low | dead-code-links | Profile photo upload exists only on the unreachable Account & security screen | Left as is. The link from Profile to Account & security was deliberately replaced by direct links to Change password and Signed-in devices in commit 7f23b84b, so the screen was superseded on purpose, and the prototype-matched Profile header has no photo contro |
| 198 | low | dead-code-links | Grow tab labels Warm leads and Listing questions as 'Coming soon' although both are live | Remove Warm leads and Questions from the coming-soon list, or turn those two cards into links to the working screens. |
## Plain wording

The 20 wording problems found, with a plainer version for each. None of these were changed.

| # | Problem | Example now | Plainer |
|---|---|---|---|
| 207 | Language picker gives a half-translated app, and draft translations cover fee, refund and consent text | Pidgin has 276 of 3,311 keys, about 9% of the 2,837 keys the app uses, so almost every screen is English with a few Pidgin buttons. Yoruba, Hausa and Igbo each have 3,175 keys; 136 are missing, 132 of | Hide the four languages from the picker, and stop following the phone locale for them, until each has had a native-speaker review. Meanwhile remove the fee, refund, consent and guarantee keys from the ha/ig/yo files so t |
| 208 | Release is described as instant, as 2 hours, and as final, on different screens | The intro says 'Release to pay instantly'. The seller header says the money arrives 'within 2 hours'. The release sheet says the buyer 'still has up to 2 hours to report any issues' after release. The | Use one sentence everywhere: 'When you release, the seller is paid in about 2 hours. You can still report a problem during those 2 hours. After that it cannot be reversed.' Intro: 'Check it, then release. The seller is p |
| 209 | App mentions a 'Cleer PIN' that does not exist | The text says releasing asks for 'your Cleer PIN once you've set one' and that paying and releasing is 'behind your PIN'. I found no PIN setup anywhere in the app; release asks for the account passwor | Scam Shield: 'Your password before money is released. Cleer asks for your Cleer password every time you release money.' WhatsApp: 'Paying and releasing money always opens the Cleer app and asks for your password.' |
| 210 | 'Cleer will never message you first on WhatsApp or by phone' is not true | Cleer sends sign-up codes on WhatsApp, sends deal updates on WhatsApp, sends riders links on WhatsApp and SMS, and voice-calls riders who cannot read. A careful user either ignores real Cleer messages | 'Cleer will never: ask for your password or a code we sent you; ask you to pay into a personal bank account; ask you to pay outside the Cleer app. Cleer messages only tell you what happened and ask you to open the app.' |
| 211 | The app says three different things about who holds the money | The intro says 'We hold the money'. The trusted-person message says 'held safely by Cleer'. The Profile row says 'Held in escrow by Flutterwave until release', and the trust page says 'through Flutter | Agree the legally correct sentence once and reuse it, for example: 'Your money is kept by Flutterwave, a licensed payment company. Cleer decides when it is released: when you confirm, or when the checking time ends.' Rem |
| 212 | Gold and Platinum perks are promised with no backend that I could find | Platinum lists 'Lowest fees', 'Account manager' and 'Same-day dispute decisions'; Gold lists 'Priority support' and 'Featured storefront'. The backend rules only contain fee cashback (Silver 10%, Gold | List only what the code does: Silver '10% of your fee back'; Gold '25% of your fee back. Your buyers get 12 hours to check, so you are paid sooner'; Platinum the same as Gold until more is built. Add the other perks back |
| 213 | Exit-survey offers promise things the product does not do | The 'slow' offer says 'Instant withdrawals are now free', but the wallet is switched off and money goes straight to the bank, so there are no withdrawals. The 'dispute' offer says 'A senior case manag | Slow: 'Tell us which payment was slow and we will check it.' with button 'Chat with support'. Dispute: 'Ask support to look at your case again.' Other: 'Tell us what went wrong. We reply between 8am and 8pm.' |
| 214 | One thing has four names: agreement, deal, transaction, order; and the other person has six | The same record is 'Agreements' in the tab, 'Start a Transaction' and 'Track transaction' elsewhere, 'deal' in Business tools and ratings, 'Order #' on the rider screen, and 'payment agreement' or 'pa | Choose one word each and replace throughout: 'deal' (the Pidgin file already uses 'Deals'), 'buyer' and 'seller'. For services keep 'buyer' and 'seller' or use 'customer'; drop vendor, provider, recipient, counterparty,  |
| 215 | Problem reporting has six names and six differently worded buttons | The buttons read 'Report issue', 'Report an Issue', 'Report a problem', 'Open dispute', 'Open a dispute', 'Problem' and 'Something wrong? Report a problem'. Status text says 'Issue reported', 'In disp | Use 'Report a problem' for every button and 'Problem reported: Cleer is checking' for every status. Replace :1273 with 'It is already on its way. To cancel now, tap Report a problem and Cleer will decide.' Keep 'dispute' |
| 216 | 'Escrow' is used on first-contact screens without ever being explained | Buttons and banners say 'Pay into escrow', 'Buy with escrow', 'ESCROW PROTECTED', 'Held in escrow' and 'frozen in escrow'. Nothing on those screens says what escrow is; the explanation sits behind Hel | Buttons: 'Pay safely: ₦X'. First mention on each pay screen: 'Cleer keeps your money safe. The seller is paid only after you get your item.' Use one status word, 'Money held', in place of secured, locked and frozen. |
| 217 | The same 2% charge is called 'gateway fee' on some screens and 'payment fee' on others | The create step asks 'Who covers the 2% gateway fee?' and the receipt says 'Gateway fee (2%)', while the breakdown card, trust page and refund text say 'Payment fee (2%)'. A user can reasonably think  | Use 'Payment fee (2%)' everywhere and add once: 'This goes to the payment company, not to Cleer.' Question: 'Who pays the 2% payment fee? Me / The seller / Half each.' |
| 218 | Login and agreement errors show developer wording with no next step | The user sees 'User already exists.', 'User does not exist.', 'User has already signed out.', 'Incorrect username or password.' (Cleer has no username, only phone or email), 'Invalid password. Please  | 'This phone number or email already has a Cleer account. Log in instead.' / 'We can't find an account with that phone number or email. Check it, or create an account.' / 'You have been logged out. Log in again.' / 'Wrong |
| 219 | NIN, BVN, CAC, RC/BN, NIMC, NIBSS, NDPA, CBN, USSD, OTP and IMEI appear before they are explained | The full names appear only inside the verify screen. Prompts elsewhere use the bare acronym, and several say NIN only although BVN is also accepted, so a person with only a BVN thinks they cannot cont | Prompts: 'Confirm who you are with your NIN (national ID number) or BVN (bank ID number).' Business: 'Add your registered business (CAC certificate) to raise your limit to ₦20 million.' 'RC number' becomes 'Company regis |
| 220 | Long, technical or legal-style sentences in consent, device and sign-in screens | The SMS consent uses US carrier boilerplate that means little in Nigeria. The device screen talks about 'remembered sign-in status', 'authenticate' and 'sessions'. The map note talks about 'map tiles  | :285 'We only text you a code when you ask for one. Your network may charge for SMS.' :3671 'These phones and computers have logged in to your account. Remove one and it must log in again next time. To log out everywhere |
| 221 | Trust Score warnings state bad things about a person as fact, and the score has no clear scale | The warning says 'They have a history of disputes or cancellations. Proceed with caution.' for any low score, even when the score is low for another reason. It shows the score as a percentage, while t | :444 'This person's Trust Score is low ({score} out of 100). Your money stays held until you confirm. Check the item carefully before you release.' :430 '{name} is new on Cleer. That is normal. Your money stays held unti |
| 222 | Bank payout has four names | The same bank account is 'Payout Destination', 'Payout Accounts', 'payout bank', 'Linked Bank Accounts' and 'your registered payout destination'. 'Payout' and 'destination' are not everyday words for  | Use 'Your bank account for payments' as the heading and 'your bank account' in sentences, for example 'Add the bank account Cleer should pay you into. It must be in your own name.' |
| 223 | 'Face ID' is used for every phone, alongside 'biometrics' elsewhere | The abroad sign-up says 'Set up Face ID', 'Face ID is on' and 'Face ID replaces SMS for log-in and releases' on any phone; I saw no platform check near these labels. Face ID is an Apple name, and most | Use 'fingerprint or face unlock' everywhere: 'Turn on fingerprint or face unlock', 'Fingerprint or face unlock is on', 'Log in with your fingerprint or face', 'This phone has no fingerprint or face unlock set up.' |
| 224 | Button capitalisation and wording vary for the same action | The same actions are written 'Login' / 'Log in', 'Logout' / 'Log out', 'Sign Up' / 'Sign up free' / 'Create account' / 'Create an account', 'Release Funds' / 'Release funds' / 'Release Payment', 'Yes, | Adopt sentence case for all buttons and one label per action: 'Log in', 'Log out', 'Create account', 'Release money', 'Yes, cancel', 'Decline', 'See all'. Delete the duplicate keys. |
| 225 | Scam check in preview mode says 'No reports found, ID verified' for any number typed | In guest mode every query that is not one of three sample values returns the sample 'clean' result: 'No reports found', 'ID verified with completed deals on Cleer', name 'Tunde B.', '34 transactions', | In guest mode run the public check (runPublic 'scamCheck' already exists at :63 and needs no sign-in). If samples stay, show them only for the three sample chips and label the card 'Example only. Sign up to check a real  |
| 226 | 474 of 3,311 English strings are unused, and class names are stored as translatable text | About 14% of keys are not referenced by any Dart file, including old promises that could be picked up again by mistake: 'Rate Cleer on Play Store', 'Click to view and resolve', 'If any amount was debi | Delete the unused keys from all five ARB files. Replace tr.xxxviewmodel with plain string literals in the logger calls and remove those keys. |
## Design: where to act

Average scores by area (1 poor, 5 good):

| Area | Colour | Plain words | Density | Clear next step |
|---|---|---|---|---|
| Sign-up and sign-in | 3.9 | 3.0 | 3.2 | 3.2 |
| Home, tabs and profile | 3.6 | 3.2 | 3.6 | 3.2 |
| Create, accept and pay | 3.9 | 3.0 | 3.5 | 2.6 |
| Agreement details, cancel, dispute | 3.8 | 2.7 | 3.8 | 2.9 |
| Delivery and tracking | 3.9 | 3.1 | 2.9 | 3.5 |
| Shop, Find a product, Scam shield | 3.6 | 3.1 | 3.2 | 3.4 |
| Business tools | 4.3 | 3.4 | 4.3 | 3.4 |
| Shop Grow tab (unused prototype screens) | 2.3 | 2.8 | 1.9 | 2.8 |

Screens to change first:

1. **Agreement details (buyer, item delivered):** about 11 blocks, the deadline stated three ways, and four jobs inside one card before "Release funds". Keep the deadline once, the checklist, and the two buttons; move the rest behind "More options".
2. **Profile:** two navy cards compete at the top, the identity card holds nine facts, and "No payout bank" is said three times. Put the person first, say each thing once.
3. **Seller's shop page:** five chips in five colours and product tiles in five background tints that mean nothing. One neutral tile colour; two chips at most.
4. **Mark as shipped (bus park):** 4 method tiles, 12 bus company chips, 5 fields, 3 uploads on one page, with the "over ₦300,000 is not tracked" warning at the bottom. Warning first, then one step at a time.
5. **Abroad sign-up step 1:** three inputs, three code options (one that does not work is still shown), four helper lines, and the main button below the fold.

Patterns across the app:

- Options that do not work are still shown ("WhatsApp: Not available yet", "Coming soon").
- The same action has different button colours and names on different screens.
- Back arrows come in three styles; some pages opened from a link have none.
- Many icon-only buttons have no label for screen readers, and many tap targets are under 40 points (11 on Find a product, 12 on Cleer Levels).
- Nothing handles large system text; 74 places use text smaller than 12 points.
- Pidgin covers 276 of 3,311 strings, so choosing it gives a mostly English app.

Every screen's scores and suggestions are in Appendix B.

## Not tested, and why

- Real phone sign-up with a text code: needs a real phone.
- A bank transfer paid through to funded: the sandbox issues an account but nothing here can pay into it.
- The staff console in a browser: staff sign-in needs an authenticator; it was covered by code review and its own tests only.
- Native phone features (camera, fingerprint, push): browser only.
- The fixes themselves on the live site: nothing was deployed.
- Each review lane stopped at 14 findings, so areas that hit the cap may hold more.

## How this was done

Seventeen reviewers each read one area of the code end to end; a second, independent reviewer then tried to disprove every finding (1 of 246 was thrown out, 62 were narrowed). Thirteen engineers fixed the clear defects with a test for each, and each lane was checked again by a reviewer against the original code. Eight designers scored 152 screenshots, with a second opinion on the worst.


## Appendix A: every finding and what happened to it

Severity: high = money wrong, data exposed or a main flow blocked; medium = a real fault with a workaround; low = minor.


### auth

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 0 | high | Quick unlock cannot be bypassed with a password, so a failed fingerprint locks the user out | `router.dart:163` | Fixed |
| 2 | high | "Account paused. Log in any time to resume" is false: nothing ever resumes the account | `handler.ts:46` | Your decision |
| 1 | medium | Reloading the code-entry page on web crashes it | `routes.g.dart:487` | Fixed |
| 3 | medium | A failure after the password is set strands the user on Create password, and other errors show as raw text | `auth_use_case.dart:493` | Fixed |
| 4 | medium | Start-up check failure leaves an endless splash spinner or drops a signed-in user on sign-up with no message | `splash_screen.dart:20` | Fixed |
| 5 | medium | Terms and Privacy links on Create password do nothing | `create_password_screen.dart:166` | Fixed |
| 6 | medium | Pasted or autofilled +234 numbers are mangled and rejected at sign-up | `nigerian_phone_formatter.dart:14` | Fixed |
| 7 | medium | Guest preview is unreachable; onboarding shows "Create an account" twice | `onboarding_screen.dart:51` | Partly fixed |
| 8 | medium | Sign-up from abroad promises six steps but the ID, bank check and device steps are never reached | `router.dart:138` | Your decision |
| 10 | medium | "Log in with biometrics" on the login screen ends on onboarding instead of signing in | `login_form.dart:269` | Fixed |
| 9 | low | SMS terms and privacy links open the testing site in every build | `sms_consent_dialog.dart:40` | Fixed |
| 11 | low | Hitting the OTP send limit shows a generic error with a support code | `amplify_auth_exception_handler.dart:41` | Fixed |
| 12 | low | Back arrow on Create account and Login throws when there is no page behind it | `app_back_button.dart:18` | Fixed |
| 13 | low | "Resend code" in password reset skips the SMS consent step that the first request requires | `reset_password_step.dart:80` | Partly fixed |

### identity

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 14 | high | Account limits are lifetime totals with no reset: individuals stop at ₦1m, businesses at ₦20m, with no way forward | `limits.ts:5` | Partly fixed |
| 15 | high | Business verification cannot be submitted in Igbo, Hausa or Yoruba: the translated role name is sent to the server | `business_verification_screen.dart:123` | Fixed |
| 16 | medium | Levels screen works out the level on the phone from the completed count alone, so it can show a level and cashback the server does not give | `routes.dart:610` | Fixed |
| 17 | medium | Levels screen promises perks that no backend code delivers | `levels_screen.dart:26` | Your decision |
| 18 | medium | The server's limit error tells the wrong person to "Verify your NIN" and shows the other party's remaining limit | `limits.ts:23` | Fixed |
| 19 | medium | Every business applicant is told "Your name wasn't found among the proprietors/directors" | `handler.ts:49` | Fixed |
| 21 | medium | A one-time fee-free promo is used up when an agreement is created, never returned if the deal is not paid, and skipped when the seller starts the deal | `handler.ts:38` | Partly fixed |
| 22 | medium | A name that differs from the sign-up name sends the customer to a 24-hour manual review without telling them why | `identity-verification-flow.ts:197` | Your decision |
| 23 | medium | BVN is offered as an equal choice, but it only passes when the provider returns a full unmasked NIN, and the failure counts against the user | `identity-verification-flow.ts:187` | Partly fixed |
| 24 | medium | Each Dojah call is cut off after 4 seconds and the paid verification request is re-sent up to three times | `dojah.ts:55` | Partly fixed |
| 25 | medium | Staff cannot undo a business verification, and rejecting an already-approved check leaves the customer verified | `handler.ts:294` | Fixed |
| 20 | low | "This isn't me" on the ID result does nothing: the name is already locked before the question is asked | `verify_identity_screen.dart:252` | Partly fixed |
| 26 | low | Profile shows "sending, receiving and accepting are paused until you verify" to phone-level users who can still transact | `profile_screen.dart:68` | Your decision |
| 27 | low | Dead code: the sign-up ID step is unreachable (and would always fail the name check), plus unused provider template and limit helpers | `routes.dart:151` | Partly fixed |

### home-activity

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 28 | medium | Delivery notification tells the buyer they have 2 hours to report a problem; the real window is 24h (12h Gold, 2h perishable) | `handler.ts:217` | Fixed |
| 29 | medium | Activity generator blames the wrong person: 'You cancelled' and 'You confirmed receipt' sent after seller cancels, disputes and auto-release | `handler.ts:131` | Your decision |
| 30 | medium | 'Mark all read' scans the first 500 rows of the whole Activity table, so the bell badge stops clearing | `handler.ts:135` | Fixed |
| 31 | medium | Home 'Needs your action' rows tell sellers to pay | `home_screen.dart:310` | Your decision |
| 32 | medium | Paid shop orders show in neither 'Need your action' nor 'Awaiting others' | `agreement_provider.dart:295` | Fixed |
| 33 | medium | Level on the Home card and Levels screen is worked out from completed count only, not the backend's rule | `home_screen.dart:70` | Fixed |
| 34 | medium | Push for non-agreement activities opens a broken agreement link | `handler.ts:33` | Fixed |
| 35 | medium | Web customers get no notification outside the app by default, and the Push switch shows on in a browser | `notification-preferences.ts:3` | Partly fixed |
| 36 | medium | Setup checklist 'Turn on notifications' can never be completed, and does nothing in a browser | `setup_checklist_card.dart:16` | Fixed |
| 37 | medium | A stream retry repeats activities and pushes that were already sent | `handler.ts:77` | Fixed |
| 38 | low | One failed background refresh replaces the Home summary card with an internet error, with no retry on desktop web | `home_screen.dart:137` | Fixed |
| 39 | low | 'How it works' under 'Protected by Cleer' opens the trust score sheet | `home_screen.dart:193` | Fixed |
| 40 | low | Failures are swallowed on the Activity screen: Mark all read and loading more | `activity_timeline_screen.dart:78` | Fixed |
| 41 | low | Action alerts carousel is never shown; its dispute and NIN alerts are commented out | `action_alerts_carousel.dart:11` | Partly fixed |

### agreements

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 42 | high | Accepting a "pay to bank account" deal in the app replaces the bank account the buyer named | `cancel.ts:317` | Partly fixed |
| 43 | high | Agreement details always shows "Paid · funds held", even for unpaid, cancelled or released deals | `agreement_details_screen.dart:988` | Fixed |
| 53 | high | Trusted person on an on-site service deal gets the goods-delivery page, and the buyer cannot see or remove them | `payment-settlement.ts:22` | Partly fixed |
| 44 | medium | Service deal with one-time payment and "On site in Nigeria" cannot be created | `additional_details_step.dart:104` | Fixed |
| 45 | medium | Bank deal screen keeps the old account name after the account number or bank is changed | `bank_account_deal_screen.dart:114` | Fixed |
| 46 | medium | App says buyer-created links are locked to one phone number; the server lets any signed-in person view and accept | `handler.ts:57` | Partly fixed |
| 47 | medium | "Their phone number (optional)" lock is silently dropped or locked to a wrong number for common Nigerian formats | `agreement_use_case.dart:267` | Fixed |
| 48 | medium | "Decline" on a buyer-created deal declines nothing and sends guests through sign-in first | `agreement_details_step.dart:99` | Partly fixed |
| 49 | medium | Create flow promises 72 hours to review remote work; one-time service deals auto-release after 24 hours | `additional_details_step.dart:689` | Your decision |
| 50 | medium | "Continue to Payment" on Send funds and the bank deal screen takes no payment | `bank_account_deal_screen.dart:173` | Your decision |
| 51 | medium | Trusted person and buyer are told the money was released when it is on hold | `trusted_person_screens.dart:232` | Fixed |
| 52 | medium | Trusted person setup rejects 0803… numbers with no explanation | `trusted_person_screens.dart:100` | Fixed |
| 55 | medium | An ordinary payment link cannot be switched off | `payment_link_detail_screen.dart:74` | Fixed |
| 54 | low | "Link security" is offered to the accepting seller and fails with not found | `agreement_details_screen.dart:260` | Fixed |

### payments-fees

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 56 | high | Bank transfer and USSD never charge the buyer's fee share; only card does | `limit-guard.ts:41` | Your decision |
| 57 | high | Payout transfer cost is charged to nobody | `handler.ts:151` | Your decision |
| 59 | high | Seller-fault refunds are fronted by Cleer and often never recovered | `cancel.ts:443` | Your decision |
| 60 | high | Card payment on the web has no way forward if the pop-up is blocked or closed | `authorizing_web_view.dart:80` | Fixed |
| 61 | high | Slow bank transfer makes the app issue a second account number | `payment_orchestrator_view_model.dart:413` | Fixed |
| 58 | medium | Full refunds for sold-out, late booking and late retainer payments leave the fee with Cleer | `rules.ts:81` | Your decision |
| 62 | medium | 'Waiting for confirmation' screen has no exit | `payment_orchestrator_view.dart:409` | Fixed |
| 63 | medium | ₦50 bank check costs Cleer two provider fees each time | `handler.ts:104` | Your decision |
| 64 | medium | Bank check says 'now your payout bank' even when the account was not saved | `handler.ts:67` | Fixed |
| 65 | medium | Fee-free promo is used up when a deal is created, not when it is paid | `handler.ts:38` | Your decision |
| 66 | medium | Refund preview and actual refund use different figures | `cancel.ts:120` | Partly fixed |
| 68 | medium | International cards are charged the same flat 2% as local payments | `handler.ts:297` | Your decision |
| 67 | low | Receipt shows the wrong paid date and never shows the payment method | `v6-actions.ts:169` | Fixed |
| 69 | low | Unused payment code left in the checkout | `payment_orchestrator_view_model.dart:78` | Partly fixed |

### delivery

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 70 | high | Rider link page: "Accept job" does nothing and the fee tick box is always disabled | `rider-web.ts:120` | Fixed |
| 71 | high | "Delivery location" map shows the seller's or buyer's own GPS position to the other side | `proof-chain.ts:20` | Partly fixed |
| 72 | high | Buyer's extra delivery payment goes to the seller after the dear courier is cancelled and a cheaper one booked | `handler.ts:534` | Fixed |
| 74 | medium | Courier-delivered orders do not auto-release at the end of the check window, although both sides are told they will | `auto-release.ts:63` | Your decision |
| 75 | medium | Bus and seller-waybill deliveries have no way forward for the seller if the buyer never confirms | `delivery_screen.dart:762` | Partly fixed |
| 76 | medium | Shop staff with the Shipping role cannot ship orders where the buyer already paid for a courier | `mark_as_shipped_view.dart:238` | Fixed |
| 77 | medium | Rider page shows raw error codes | `handler.ts:61` | Fixed |
| 78 | medium | Buyer is given a handover code on Cleer-booked courier deliveries that nobody can use, and cannot confirm receipt until the courier reports | `delivery_screen.dart:894` | Your decision |
| 73 | low | Journey script is out of date with the rider gateway, and would not catch the broken page | `test-testing-journeys.py:441` | Fixed |
| 79 | low | Rider SMS asks for a seller code that does not exist on basic phones, and USSD/voice cannot enter one once it does | `handler.ts:600` | Fixed |
| 80 | low | Cancel dialog says the buyer will be notified, but nothing is sent | `handler.ts:539` | Your decision |
| 81 | low | "Rider is at your door" card is shown to the seller and before the rider can act; its button can open a "link no longer active" screen | `delivery_screen.dart:141` | Your decision |
| 82 | low | Rider page shows a referral-style production address, a fixed "Live ETA" line, and never shows a pickup address | `rider-web.ts:125` | Your decision |
| 83 | low | Unused delivery screens and sheets still in the app | `bus_shipment_screen.dart:16` | Partly fixed |

### disputes-cancel

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 84 | high | Buyer tapping Accept on a seller's unanswered cancel request releases the money to the seller | `handler.ts:128` | Fixed |
| 85 | high | Dismissing the optional-note dialog accepts the refund; withdrawing a dispute has no confirmation | `dispute_screen.dart:153` | Fixed |
| 86 | high | Service deals are auto-paid to the seller a day after the due date with no proof, before the buyer's non-delivery cancel date | `handler.ts:98` | Your decision |
| 87 | medium | Shop and payment-link buyers lose 5 Trust Score points for abandoning an unpaid checkout, and are told the other party accepted | `cancel.ts:135` | Your decision |
| 88 | medium | Refund preview is understated for bank transfer and USSD payers | `cancel.ts:114` | Partly fixed |
| 89 | medium | The person a dispute is against never sees what was claimed, and system reasons show as raw codes | `dispute_screen.dart:176` | Fixed |
| 90 | medium | Cleer guarantee page promises repayment up to ₦2,000,000 per deal with nothing behind it | `trust_more_screens.dart:80` | Your decision |
| 91 | medium | Either party can create a Dispute row directly, which blocks the real dispute flow and can show a fake decision | `dispute.ts:40` | Fixed |
| 92 | medium | "Cancel & refund" opens an empty sheet in a disputed deal, and cancel options fail silently | `cancel_widgets.dart:45` | Fixed |
| 93 | medium | Refunds that are blocked leave the buyer with "Your refund has started" and nothing on screen | `handler.ts:88` | Fixed |
| 95 | medium | One bad record stops every later step of the 5-minute sweep, and the run still reports no error | `handler.ts:58` | Fixed |
| 94 | low | Refund tile shows an arbitrary refund when there is more than one | `cancel_widgets.dart:317` | Fixed |
| 96 | low | Silent-respondent escalation and release reminders only look at the first 500 rows | `handler.ts:158` | Fixed |
| 97 | low | Old report-issue screens and the direct dispute-create path are unreachable dead code | `report_issue_view_model.dart:194` | Needs database change |

### storefront

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 98 | high | Creating or editing a shop with City left blank fails, but the app says it worked | `handler.ts:138` | Fixed |
| 99 | medium | Find a product misses shops whose city does not exactly equal the buyer's area name | `nearby-storefronts.ts:87` | Fixed |
| 100 | medium | With a promo code applied, the buyer is shown the full price all the way to checkout | `public_storefront_screen.dart:347` | Fixed |
| 101 | medium | A shop shows at most its first 100 listings ever created; newer ones vanish | `amplify_v5_service_client.dart:299` | Fixed |
| 102 | medium | Find a product only looks at the first 20 shops in a city | `nearby-storefronts.ts:89` | Your decision |
| 103 | medium | Store views are never counted, so the seller always sees 0 | `my_storefront_screen.dart:154` | Fixed |
| 104 | medium | Remove deletes a listing at once with no confirm or undo, and a removed appointment time can never be listed again | `my_storefront_screen.dart:372` | Partly fixed |
| 106 | medium | A photo added to a listing cannot be taken off | `my_storefront_screen.dart:715` | Fixed |
| 105 | low | Answered questions on appointment listings never show to buyers | `listing-questions.ts:84` | Fixed |
| 107 | low | Staff invite phone box cuts off numbers typed as +234 or 234 | `staff_tools.dart:124` | Fixed |
| 108 | low | Grow tab says Videos and Questions are 'Coming soon' though both are live; bundles and boost are built on the backend with no way in | `storefront_grow_tab.dart:536` | Your decision |
| 109 | low | Every shop page view works out seller card figures that no reachable screen shows, and the lookup runs twice | `handler.ts:117` | Fixed |
| 110 | low | proto/ storefront screens, BadgeProtoScreen and SellerCardScreen are unused and carry made-up data | `store_proto_screen.dart:1` | Follow-up |
| 111 | low | Find a product's back arrow does nothing when the page is opened directly in a browser | `nearby_storefronts_screen.dart:355` | Fixed |

### business-growth

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 112 | high | Monthly statements are always empty: the builder filters on fields the models do not have | `statement.ts:31` | Fixed |
| 113 | high | Referral withdrawal refuses most users: payout account lookup scans only 5 rows | `handler.ts:173` | Fixed |
| 114 | high | A failed referral payout empties the balance and leaves it stuck as 'awaiting confirmation' | `handler.ts:192` | Partly fixed |
| 115 | high | Statements and the statement email setting stay cached after sign-out, so the next account on the phone sees them | `v6_providers.dart:273` | Fixed |
| 116 | medium | Receipt shows the agreement's creation date as the payment date and never shows 'Paid with' | `v6-actions.ts:169` | Fixed |
| 117 | medium | Seller's receipt total is the full amount, even when the seller pays the fee or part of it was delivery | `v6-actions.ts:178` | Fixed |
| 118 | medium | Levels screen shows a level and perks the backend does not grant | `routes.dart:611` | Partly fixed |
| 121 | medium | The scheduled monthly statement email still goes to unconfirmed addresses | `handler.ts:84` | Fixed |
| 122 | medium | Customers, Staff and staff-shop screens show an 'empty' message when loading actually failed | `real_tools.dart:275` | Fixed |
| 119 | low | Ten Business tools tiles only show a toast and drop the seller on a general list; three tile labels promise things the screen does not do | `business_tools_screen.dart:85` | Follow-up |
| 120 | low | Look-around users tap 'Business tools' and are bounced back to Profile; about 3,800 lines of demo screens are unreachable | `router.dart:118` | Your decision |
| 123 | low | Staff invite and Check a buyer cannot take a number typed or pasted in +234 form | `staff_tools.dart:124` | Fixed |
| 124 | low | Statement months are cut at UTC midnight, while dates are shown in Lagos time and My books uses Lagos months | `statement.ts:8` | Fixed |
| 125 | low | Referral copy does not match what happens: '₦500 off' is a later bonus, and 'friends joined' leaves out friends who already earned | `referrals_screen.dart:39` | Your decision |

### profile-security

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 126 | high | App refuses the user's own bank account that the backend would accept (name check differs) | `payout_destination_view_model.dart:103` | Partly fixed |
| 127 | high | Exit offer gives any account a fee-free deal up to N1,000,000 that Cleer pays for | `handler.ts:36` | Your decision |
| 129 | high | Paused account can never be resumed from the app | `profile_screen.dart:391` | Fixed |
| 128 | medium | Close account sheet promises offers the backend does not deliver | `exit_survey_sheet.dart:33` | Your decision |
| 130 | medium | "Close my account anyway" closes the account on one tap with no confirmation | `exit_survey_sheet.dart:68` | Partly fixed |
| 131 | medium | A saved payout bank account cannot be removed | `payout_destination_card.dart:85` | Needs database change |
| 132 | medium | Profile labels an arbitrary bank "Default"; shop and link orders pay a different one | `profile_screen.dart:55` | Partly fixed |
| 133 | medium | Fees page states a 24-hour hold on a new payout bank that is not applied | `trust_screens.dart:110` | Your decision |
| 135 | medium | Report button on the public scam checker does nothing for signed-out visitors | `scam_shield_screen.dart:77` | Fixed |
| 136 | medium | Privacy switches for offers, analytics and delivery location are saved but never used | `policy_screens.dart:152` | Your decision |
| 137 | medium | Bank lookup failure on poor network shows a raw error object | `add_bank_account_bottom_sheet.dart:145` | Fixed |
| 138 | medium | "Close account · delete data" only jumps to Profile, and closing deletes nothing | `routes.dart:549` | Your decision |
| 134 | low | Scam shield in preview mode shows a made-up "No reports found" for any number typed | `scam_shield_screen.dart:57` | Fixed |
| 139 | low | Account and security screen is unreachable; its photo upload error is swallowed | `routes.dart:522` | Your decision |

### support

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 140 | high | Staff "reply and resolve" is never seen by the customer; staff replies send no notification | `handler.ts:396` | Fixed |
| 141 | high | Support thread lookup is a 50-row table scan, so customers lose their thread once the table grows | `handler.ts:395` | Fixed |
| 142 | medium | In-app chat can load the customer's WhatsApp thread instead of an in-app one | `handler.ts:396` | Fixed |
| 143 | medium | Ava's idle timer archives the chat 2.5 minutes after the button was last touched, and hides the help button | `ava_button.dart:56` | Partly fixed |
| 144 | medium | Ava looks up the customer's agreements with a 200-row scan and can say they have none | `handler.ts:126` | Fixed |
| 145 | medium | A photo sent to Ava's chat reaches nobody, is not shown, and upload failures are silent | `handler.ts:419` | Fixed |
| 146 | medium | Output filter replaces correct Ava answers with a refusal | `support-guardrails.ts:53` | Fixed |
| 147 | medium | Input filter blocks ordinary NIN, BVN and PIN questions as data theft | `support-guardrails.ts:44` | Partly fixed |
| 148 | medium | WhatsApp: saying "hello" or "good morning" while waiting for staff removes the chat from the staff queue | `assistant.ts:54` | Fixed |
| 149 | medium | WhatsApp assistant failures and rate limits leave the customer with silence and staff unaware | `handler.ts:94` | Fixed |
| 150 | medium | Phone numbers, account numbers and transfer references are erased from support messages before staff see them | `handler.ts:53` | Your decision |
| 151 | medium | Agreement chat scanner flags Cleer's own links, OPay and "send it directly" as paying outside Cleer | `handler.ts:17` | Fixed |
| 152 | medium | Typed support message is discarded if sent while Ava is still replying or the thread failed to load | `support_chat_screen.dart:59` | Fixed |
| 153 | low | Chat says "Online · human agent" and "reply within a few minutes" when the request is only queued | `support_chat_screen.dart:80` | Your decision |

### admin

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 154 | high | Approved four-eyes requests cannot be carried out by Finance Ops, Risk Analysts or Support Agents | `team_page.dart:272` | Fixed |
| 155 | high | "Try the payout again" miscounts failed payouts, so the payout is put back on hold without being tried | `handler.ts:522` | Fixed |
| 158 | high | Disputes queue, business-check queue, deal history and cancellation figures read only one page of a table scan | `handler.ts:148` | Fixed |
| 156 | medium | A payout held for a bank-name mismatch can only be released by two super admins | `transactions_page.dart:602` | Partly fixed |
| 157 | medium | Account controls links send Supervisors, Finance Ops and Support Agents to Overview; Supervisors cannot freeze or unfreeze anyone | `admin_router.dart:56` | Fixed |
| 159 | medium | 30-day suspensions may never end by themselves, and staff have no way to lift one | `handler.ts:68` | Fixed |
| 160 | medium | Extra-permission chips never show their state and can only give a permission, never take it away | `team_page.dart:199` | Fixed |
| 161 | medium | With one super admin, role changes, permission changes and security rules can never be approved; expired requests still look approvable | `handler.ts:249` | Partly fixed |
| 162 | medium | Activity log marks every successful sensitive action as a stopped attempt, and shows an arbitrary 300 rows instead of the newest | `team_page.dart:38` | Fixed |
| 163 | medium | Customer page always says the phone is "not verified" | `admin-redaction.ts:22` | Fixed |
| 165 | medium | "Pay a different bank account" cannot be used as built, and does not reset the failed-attempt count | `transactions_page.dart:358` | Fixed |
| 166 | medium | Customer data-export requests cannot be fulfilled from the console | `handler.ts:466` | Partly fixed |
| 164 | low | Placeholder names, unlinked duplicate sign-ups and no staff action for an unfinished sign-up (the known oddity) | `customer-journey.ts:15` | Your decision |
| 167 | low | Suspend dialog promises the customer is told, but nothing is sent | `suspend_account_dialog.dart:112` | Your decision |

### backend-money

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 168 | high | Payout or refund with an unclear provider reply stays PENDING for ever: no automatic check and no staff tool | `handler.ts:160` | Partly fixed |
| 169 | high | A milestone payout placed on hold cannot be released by any staff action | `handler.ts:521` | Fixed |
| 170 | high | Dispute decided on a milestone deal that has already paid a milestone can never pay out | `handler.ts:294` | Fixed |
| 171 | high | The buyer's share of a split decision (or unused courier fee) is never retried if the refund fails | `handler.ts:246` | Partly fixed |
| 172 | high | Staff Retry payout reads only the first page of payouts, so the attempt counter is not reset and the hold returns | `handler.ts:522` | Fixed |
| 173 | high | Active milestone on the agreement stops updating once the Milestone table passes one scan page | `handler.ts:44` | Fixed |
| 177 | high | Milestones are paid on the calendar date plus 72 hours of buyer silence, with no action by the seller, and the buyer is not warned | `handler.ts:117` | Your decision |
| 174 | medium | Three payout attempts are used up in about ten minutes, and rate limits or an expired token count as failures | `handler.ts:116` | Partly fixed |
| 175 | medium | A refund that fails after it was accepted is marked FAILED silently: no staff case, no message to the buyer, no retry | `handler.ts:197` | Fixed |
| 176 | medium | Buyer courier charges can be handed back to the buyer when the refund or payout is delayed to a later sweep | `handler.ts:304` | Fixed |
| 178 | medium | One bad record stops the whole 5-minute run: auto-release, milestone release, dispute escalation and cancellation deadlines | `handler.ts:58` | Fixed |
| 179 | medium | Seller is told to fix a bank name mismatch in their profile, but that does not free the payout | `handler.ts:57` | Your decision |
| 180 | low | Scheduled jobs read only the first page of filtered lists: duplicate daily cases, missed dispute escalations and reminders | `handler.ts:24` | Fixed |
| 181 | low | Referral bonus, cashback and completed-deal count can be lost without anyone knowing; the alarm for it can never fire | `handler.ts:103` | Fixed |

### data-layer

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 182 | high | Milestones and saved bank accounts are read with a table scan capped at 100 rows, so they go missing as the tables grow | `amplify_milestone_service_client.dart:40` | Partly fixed |
| 183 | high | Agreement lists scan the whole Agreement table; Completed tab and lifetime totals come from the first 100 scanned rows | `amplify_agreement_service_client.dart:283` | Partly fixed |
| 184 | medium | Create agreement, 'Use a bank account instead' can never complete | `agreement_use_case.dart:206` | Fixed |
| 185 | medium | Server refusals reach customers as raw 'CODE/sentence' text on agreement create, update, accept and payment confirmation | `client_write.dart:16` | Fixed |
| 186 | medium | A 15 second client timeout on a non-idempotent create can produce duplicate agreements on slow networks | `amplify_agreement_repository_impl.dart:109` | Fixed |
| 187 | medium | A failed background refresh replaces a loaded list or agreement with an error screen | `agreement_provider.dart:59` | Fixed |
| 188 | medium | 'Offline' is decided by one request to a third-party host, and it disables Create agreement | `network_service_client.dart:15` | Partly fixed |
| 189 | medium | A seller can delete a bank account that active agreements pay out to | `amplify_payout_destination_service_client.dart:52` | Your decision |
| 190 | medium | Declined payments, wrong OTP, limits and insufficient funds have no customer sentence | `amplify_api_exception_handler.dart:49` | Fixed |
| 191 | low | Guard refusals and other direct-model errors lose their reason and show as a generic permission error | `api_error_checker.dart:7` | Partly fixed |
| 192 | low | Completed agreements tab prints the raw error object | `completed_agreements_view.dart:50` | Fixed |
| 193 | low | Legacy data-layer paths that the server now always refuses or that nothing calls | `amplify_agreement_repository_impl.dart:300` | Partly fixed |

### dead-code-links

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 194 | high | Paused accounts can never be resumed: the app never calls the 'resume' action | `handler.ts:48` | Fixed |
| 195 | medium | SMS terms and SMS privacy links are hard-coded to testing.cleerpayments.com | `sms_consent_dialog.dart:40` | Fixed |
| 196 | low | Guest 'look around' mode has no entry point, and /preview is not actually public | `routes.dart:159` | Your decision |
| 197 | low | Profile photo upload exists only on the unreachable Account & security screen | `routes.dart:363` | Your decision |
| 198 | low | Grow tab labels Warm leads and Listing questions as 'Coming soon' although both are live | `storefront_grow_tab.dart:538` | Your decision |
| 199 | low | Seven Business tools tiles only show a hint and drop the seller on a list | `business_tools_screen.dart:86` | Partly fixed |
| 200 | low | Payment link detail page spins forever when the link is missing or the list fails to load | `routes.dart:578` | Fixed |
| 201 | low | Admin console shows storefront web addresses on cleer.ng, a host the product does not use | `app_en.arb:858` | Fixed |
| 202 | low | Privacy page 'Close account' goes to the top of Profile; /abroad loses signed-out visitors | `routes.dart:548` | Partly fixed |
| 203 | low | Backend PIN, wallet and sandbox operations exist with no caller in either app | `handler.ts:143` | Partly fixed |
| 204 | low | About 4,400 lines in 21 files are unreachable from main.dart, plus three routed screens nobody links to | `store_proto_screen.dart:65` | Partly fixed |
| 205 | low | 468 of 3,311 customer ARB keys and 212 of 485 admin ARB keys are unused; Pidgin has 8% of the keys | `app_en.arb` | Partly fixed |
| 206 | low | Stale TODO markers; one hides web behaviour after a cancelled payment | `payment_orchestrator_view.dart:49` | Partly fixed |

### wording

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 207 | medium | Language picker gives a half-translated app, and draft translations cover fee, refund and consent text | `profile_screen.dart:1236` | Recommendation |
| 208 | medium | Release is described as instant, as 2 hours, and as final, on different screens | `app_en.arb:3276` | Recommendation |
| 209 | medium | App mentions a 'Cleer PIN' that does not exist | `scam_shield_screen.dart:325` | Recommendation |
| 211 | medium | The app says three different things about who holds the money | `app_en.arb:4976` | Recommendation |
| 212 | medium | Gold and Platinum perks are promised with no backend that I could find | `levels_screen.dart:27` | Recommendation |
| 213 | medium | Exit-survey offers promise things the product does not do | `exit_survey_sheet.dart:34` | Recommendation |
| 225 | medium | Scam check in preview mode says 'No reports found, ID verified' for any number typed | `scam_shield_screen.dart:57` | Recommendation |
| 210 | low | 'Cleer will never message you first on WhatsApp or by phone' is not true | `scam_shield_screen.dart:329` | Recommendation |
| 214 | low | One thing has four names: agreement, deal, transaction, order; and the other person has six | `app_en.arb:379` | Recommendation |
| 215 | low | Problem reporting has six names and six differently worded buttons | `app_en.arb:2886` | Recommendation |
| 216 | low | 'Escrow' is used on first-contact screens without ever being explained | `app_en.arb:1390` | Recommendation |
| 217 | low | The same 2% charge is called 'gateway fee' on some screens and 'payment fee' on others | `app_en.arb:1128` | Recommendation |
| 218 | low | Login and agreement errors show developer wording with no next step | `error_messages.dart:24` | Recommendation |
| 219 | low | NIN, BVN, CAC, RC/BN, NIMC, NIBSS, NDPA, CBN, USSD, OTP and IMEI appear before they are explained | `app_en.arb:401` | Recommendation |
| 220 | low | Long, technical or legal-style sentences in consent, device and sign-in screens | `app_en.arb:285` | Recommendation |
| 221 | low | Trust Score warnings state bad things about a person as fact, and the score has no clear scale | `app_en.arb:444` | Recommendation |
| 222 | low | Bank payout has four names | `app_en.arb:361` | Recommendation |
| 223 | low | 'Face ID' is used for every phone, alongside 'biometrics' elsewhere | `app_en.arb:2075` | Recommendation |
| 224 | low | Button capitalisation and wording vary for the same action | `login_form.dart:247` | Recommendation |
| 226 | low | 474 of 3,311 English strings are unused, and class names are stored as translatable text | `app_en.arb:3146` | Recommendation |

### business-fit

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 227 | high | Milestone payout on hold cannot be released by staff (service providers stuck) - BLOCKS LAUNCH | `handler.ts:521` | Your decision |
| 229 | high | Inspection reminders do not reach web or abroad buyers by default, yet auto-release is final - BLOCKS LAUNCH | `notification-preferences.ts:3` | Your decision |
| 231 | high | Account limits are lifetime caps with no reset and no tier above N20m - BLOCKS LAUNCH for shops and regular users | `limits.ts:5` | Your decision |
| 228 | medium | Underpaid, late or unmatched bank transfers cannot be refunded through the product - BLOCKS LAUNCH | `collection-refresh.ts:44` | Your decision |
| 230 | medium | Chargebacks and provider payment disputes are not handled at all - BLOCKS LAUNCH if cards are switched on, follow soon otherwise | `handler.ts:60` | Your decision |
| 232 | medium | Cleer earns nothing and pays several costs itself, against the 'Cleer absorbs no fee' rule - decide before launch | `rules.ts:8` | Your decision |
| 233 | medium | A refused reward withdrawal empties the balance and stays pending for ever - should follow soon | `handler.ts:193` | Your decision |
| 234 | medium | Customer data export (NDPA) is promised in 72 hours but staff cannot fulfil it from the console - BLOCKS LAUNCH (data protection) | `handler.ts:466` | Your decision |
| 235 | medium | 'Close account & delete data' deletes nothing - follow soon (data protection) | `handler.ts:67` | Your decision |
| 236 | medium | No record that a customer accepted the terms or privacy policy - BLOCKS LAUNCH (regulatory) | `create_password_screen.dart:158` | Your decision |
| 237 | medium | Policies and help text promise OPay, cards, 24-hour refunds and custody 'by Cleer' that the product or the money-flow brief do not support - BLOCKS LAUNCH (wording) | `policies.dart:29` | Your decision |
| 239 | medium | Partial refunds exist only as a 10-90% dispute split; no fixed-amount refund and nothing after release - follow soon | `handler.ts:406` | Your decision |
| 240 | medium | Finance has no daily report, no export and only a partial reconciliation - follow soon | `handler.ts:20` | Your decision |
| 241 | medium | Identity checks default to a mock provider; no real provider is chosen - BLOCKS LAUNCH | `identity-provider.ts:113` | Your decision |
| 243 | medium | Staff audit trail shows an arbitrary 300 entries, not the latest, with no date filter or export - follow soon | `handler.ts:276` | Your decision |
| 238 | low | A relative abroad cannot pay unless they hold a Nigerian bank account - follow soon (diaspora is a named customer group) | `payment-capabilities.ts:8` | Your decision |
| 242 | low | Overdue dispute responses stop being escalated once there are more than 500 disputes | `handler.ts:158` | Your decision |
| 244 | low | Wallet is switched off everywhere; leftover wallet code would crash if the switch were flipped - optional | `wallet_provider.dart:30` | Your decision |
## Appendix B: every screen scored

Scores are 1 (poor) to 5 (good), judged from the screenshot. "Seen by both" means a second reviewer confirmed the problem.


### sign-up and sign-in

Repeating problems:

- Jargon is concentrated in the identity and password steps: NIN, BVN, NIMC, CBN, 'fintechs', 'legal name', 'payout', 'trust-score', 'burner accounts', 'transact', 'biometrics', 'approve releases on new devices', 'verification', 'account recovery', 'SMS sender awaits activation'. Each needs a plain replacement or a short gloss the
- The disabled main button is always light grey with grey text and gives no reason. On a cheap phone in sunlight it looks missing. Keep the button in brand colour and explain on tap, or show a short reason under it every time.
- The main button changes colour between screens: mint on some steps (Verify NIN, Yes that's me, Take selfie, Check availability), navy on others (Try again, Re-enter NIN, Continue, Log in instead), invisible on the welcome slide. Pick one rule and apply it everywhere.
- The link 'Verify later · transact below N10,000 in total' is pinned to every step-3 screen, including ones where it makes no sense (already under review, duplicate NIN, record already found). It is the largest blue text on those screens and competes with the main button. Show it only on the NIN entry screen, smaller, worded 'Do 
- The Nigerian and international routes look like two different products: 'Step 1 of 4' with a navy progress bar versus 'Step 1 of 6' with a mint bar, navy heading and an icon tile. Button labels also vary for the same action: 'Send code' / 'Request Code' / 'Check availability', 'Login' / 'Log in', Title Case versus sentence case.
- Options that do not work are still displayed ('WhatsApp - Not available yet', all three code channels unavailable with one still selected in mint). Unavailable choices should be hidden, and a blocked state should be a short message screen, not a full form.

| Screen | Colour | Plain words | Density | Next step | Main problems | Suggested change |
|---|---|---|---|---|---|---|
| pub_onboarding | 4 | 4 | 4 | 2 | Problem: main new-user action effectively missing. A 'Create an account' label sits above the outlined button in near-black on navy with no button fil / Problem: the only readable 'Create an account' is a small light blue text link with an icon at the very bottom, below the outlined 'I already have an | Restore the filled mint button with navy text 'Create an account' as the first and biggest button; keep 'I already have an account' as the outlined bu / Fill the empty middle with one simple picture (buyer -> padlock -> seller) or pull the buttons up so the screen does not look broken. |
| pub_login | 4 | 4 | 4 | 3 | Problem: 'NG +234' country picker sits beside a field that also takes an email, and the helper line has to explain it. / Problem: label 'Phone or email' is repeated word for word as the placeholder; no format example. | Hide the country picker until the user types digits, or default to phone with a small 'Use email instead' link under the field. / Use an example as the placeholder: '0803 555 1234'. Accept the number with or without the leading 0. |
| pub_create_account | 4 | 3 | 3 | 3 | Problem: the NIN / BVN / 'legal name' / 'verified' line is shown on the very first step. / Problem: the mint 'Using a non-Nigerian number?' card is the largest and only coloured block and draws the eye away from the phone field (it is a pale | Delete the NIN/BVN sentence here; say it on step 3 where it is needed. / Shrink the international card to one text link under the field: 'My number is not Nigerian'. |
| pub_signup_abroad | 3 | 3 | 2 | 2 | Problem: country picker, phone, email, three delivery options and four helper lines on one screen; the main button is not visible in this viewport. / Problem: 'Step 1 of 6' with a mint progress bar here versus 'Step 1 of 4' with a navy bar on the Nigerian route. | Remove the WhatsApp row until it works. / If only email works for a country, do not show a choice at all: just say 'We will send your code to this email.' |
| pub_login_forgot_password | 4 | 4 | 5 | 3 | Problem: picker and phone field are not lined up; the label sits over the field only, so the picker starts about 25px (12pt) higher. / Problem: '803 555 1234' is dark enough to look typed in while the button is disabled. (I cannot prove from a still that it is a placeholder, but the d | Put one label 'Phone number' above both controls and align their tops and heights. / Make the placeholder clearly lighter, and accept numbers with or without the first 0 so the helper line can go. |
| su2 | 5 | 4 | 5 | 4 | Problem: calm screen with one job; minor issues only. / Problem: six code boxes are very pale grey on off-white with a faint border. | Give the code boxes a clear mid-grey border and a navy border on the active box. / Rename 'Verify' to 'Continue', or submit automatically after the sixth digit. |
| su3_enter | 4 | 2 | 2 | 3 | Problem: jargon-heavy; every listed term (NIN, BVN, NIMC, CBN, fintechs, burner accounts, trust-score resets, Payouts, legal name, consent box, transa / Problem: too many blocks, about ten separate things to read. | Cut the intro to: 'Type your NIN or BVN. We use it to check your real name, so nobody can pretend to be you.' / Spell the tabs: 'NIN (national ID number)' and 'BVN (bank number)'. |
| su3_enter_ok | 4 | 2 | 2 | 4 | Problem: same wording and density problems as the empty state. / Problem: main button moves down about 44px (22pt) because the helper line under it disappears (button top y=1400px empty versus y=1444px filled). | Keep the button in a fixed place in both states (reserve the helper line's space or pin the button to the bottom). / Group typed digits as 3-4-4 to match the placeholder. |
| su3_found | 4 | 3 | 4 | 5 | Problem: good screen with one clear question and one clear mint answer. / Problem: sub-line 'NIN ••• · matched to +234 803 555 1234' wraps and leaves '1234' alone, with an odd gap after the dots. | Reword sub-title: 'This is the name on your NIN.' / Change card label 'LEGAL NAME' to 'Your name'. Show the sub-line on one line: 'NIN ending 482'; drop the phone number. |
| su3_nomatch | 4 | 3 | 4 | 4 | Problem: message contradicts itself: 'For your safety we can't open an account.' then 'Try again in good light, or chat with us.' / Problem: '2 attempts left today' is the smallest, palest text on the screen. | Rewrite: heading 'Your photo did not match'; body 'Your selfie does not look like the photo on your NIN. Stand facing a window or light and try again. / Make the tries-left line normal size and dark. |
| su3_notme | 3 | 3 | 4 | 4 | Problem: red stop-sign icon under a gentle heading ('Let's check that NIN'); alarm without cause. / Problem: 'someone may be using your number' is frightening and unclear about which number. | Use the amber warning or blue info icon instead of red. / Rewrite: heading 'Check your NIN'; body 'The name we found is not yours. You may have typed a wrong digit. Type your NIN again. If it is still wrong, |
| su3_review | 5 | 4 | 4 | 3 | Problem: calm and short; blue for waiting is appropriate. / Problem: 'We're reviewing it' does not say what 'it' is. | Rewrite: heading 'We are checking your details'; body 'A person at Cleer will check within 24 hours. We will send you a text when it is done. Until th / Rename 'Continue' to 'Finish setting up'. |
| su3_selfie | 4 | 4 | 4 | 5 | One of the best screens in the group: clear title, clear reason, one obvious mint button. / The tip box packs four instructions into one paragraph of small text; hard to follow for a second-language reader. | Turn the tip into three short lines with ticks: 'Face the light', 'Hold the phone in front of your face', 'Only you in the photo'. / Delete the 'Tap Take selfie to open your camera.' line. |
| su3_dup | 5 | 3 | 4 | 4 | Good structure: the two real choices ('Log in instead', 'I changed my number') are plainly worded. / The body is four short sentences run together; 'It's linked to another phone number. Log in there.' is terse and 'there' is unclear. | Rewrite: heading 'You already have a Cleer account'; body 'This NIN is used on an account with a phone number ending 1234. Log in with that number. If / Remove the 'Verify later' link on this screen. |
| su4 | 3 | 2 | 2 | 3 | The title says 'Create a password' but the first two fields are First name and Last name. This also contradicts step 3, which said the name comes from / 'You'll need it to approve releases on new devices.' is jargon ('releases', 'devices') and not the main reason for a password. | Remove the name fields when the name already came from NIN/BVN; if the user skipped that step, put names on their own screen titled 'What is your name / Rewrite subtitle: 'You will use this password to log in.' |
| su4_short | 3 | 2 | 2 | 3 | On a short phone the form does not fit: the title and step counter have scrolled away and the 'First name' label is cut by the top edge. This is what  / Same content problems as the tall version: names on a 'password' step, three kinds of password guidance, 'biometrics', unreadable terms links. | Split into two screens (name, then password) so each fits a small phone without scrolling. / Collapse the four rules into one line and remove the strength bar to save about 90pt. |
| su4b | 3 | 2 | 2 | 3 | Same as the empty step 4: the title promises a password but the user is first typing a name, which step 3 said could not be edited. / Password help is tripled (bar, hint line, four rules) with technical words 'characters', 'uppercase', 'lowercase'. | Same as step 4: remove or separate the name fields, one-line password rule, rename the fingerprint option, underline legal links. / When the button is tapped while incomplete, scroll to and highlight the first missing field with a plain message such as 'Type your last name'. |
| sms-consent-unchecked | 4 | 2 | 3 | 3 | An extra pop-up with a tick box stands between the user and the code they just asked for. For a first-time user this is one more hurdle. / The small print is US-style legal language: 'Frequency varies by request. Message and data rates may apply. Reply STOP to opt out or HELP for help. Th | If the law allows, drop the tick box and make the button itself the agreement: 'By tapping Send code you agree to get a text with your code.' / Rewrite: title 'We will text you a code'; body 'Cleer only texts you codes that you ask for. Your network may charge for texts. You can use email inst |
| international-signup-mobile | 4 | 3 | 3 | 3 | Same issues as the live create-account screen: NIN/BVN/'legal name' mentioned too early, and the mint card for a minority case is the loudest block. / The card text is long: 'Choose your country code and enter your number. You'll also add an email address for verification and account updates.' Then t | Replace the card with one link under the field: 'My number is not Nigerian'. / If the card stays, cut it to: 'Phone number from another country? Tap here.' |
| abroad-signup-pending-mobile | 3 | 2 | 1 | 1 | This is a dead end dressed up as a form. The blue box says sign-up is not available, yet the full form, three options and a bright mint button are sti / All three delivery options say 'Not available yet', but SMS is still shown as selected with the mint highlight. Mint (the 'go' colour) is marking some | When nothing is available, show only a short screen: heading 'Sign-up with US and Canada numbers is not ready yet'; body 'We cannot send codes to thes / Hide the form fields, the three options, the accordion and 'Check availability' in this state. |
| login-international-mobile | 4 | 3 | 4 | 3 | Same issues as the live login: a country picker beside a field that also takes email, label repeated as placeholder, 'Login' vs 'Log in'. / The outlined 'Log in with biometrics' button is crisper and more visible than the grey disabled 'Login' above it, so the secondary action looks like t | Rename to 'Log in with fingerprint or face'. For returning users on a phone that has it switched on, show this as the first, filled button and put the / Keep 'Log in' navy and visible at all times; show an error on tap if fields are empty. |

### home, tabs and profile

Repeating problems:

- Two screens (Refer & earn as sc_referrals.png, Receipt) were captured as a bare spinner and two (Payout Destination, Support chat) show the same server error CLR-500-IE6C, so 4 of 19 screens could not be judged on their real content. Loading has no placeholder layout or message, and the error states offer no direct route to a pe
- Too many names for the same thing: 'agreement', 'transaction' and 'deal' are all used (Agreements tab, 'Start a transaction', 'Check your deals'); 'Verify link', 'Verify a link' and 'Scam Shield' name one feature; 'payout bank', 'Payout account' and 'Payout Destination' name another.
- Escrow jargon repeats across the group: 'escrow', 'release/released', 'payout', 'funds', 'dispute', 'pending', 'auto-release', 'biometric', 'push notifications', 'NIN', 'CAC', 'BN/RC number', 'storefront', 'Trust 92'. The helper lines are usually plainer than the headings and should replace them.
- Buttons and links that do not say what happens: 'Review' (twice on Home), 'Action required', 'Manage', 'Human', 'Not me', 'Open WhatsApp', 'Refresh'.
- Decorative colour: list and activity icons use five or more unrelated tints (green, peach, lavender, pink, blue) on Home and Profile, and red is used for non-errors (red shield on 'Verify a link', red 'Not Added' pill, red Instagram tile). Status colours lose their meaning.
- Repetition inside a screen: 'needs your action' twice on Home, 'no payout bank' three times on Profile, 'Coming soon' twice on Wallet, status in both title and pill on Agreements, two near-identical mint buttons on the signed-out agreement preview.

| Screen | Colour | Plain words | Density | Next step | Main problems | Suggested change |
|---|---|---|---|---|---|---|
| home | 3 | 3 | 2 | 3 | The same 'needs your action: 2' count appears twice: in the navy card cell 'Need your action 2' and again as the 'Needs your action 2' section lower d / The navy card gives a quarter of its space to 'Cleer Wallet - Coming soon', a feature that does not exist yet, in a cream/yellow colour used nowhere e | Remove the 'Need your action' and 'Awaiting others' cells from the navy card, or remove the section below; keep one. Simplest: navy card shows only th / Remove the 'Cleer Wallet - Coming soon' cell from Home; leave it in Profile only. |
| tab_agreements | 3 | 2 | 3 | 3 | 'Pay to a bank account' is a large, right-aligned text link floating between the Ongoing/Completed switch and the filter chips. It has no icon, no con / Two layers of filtering stacked: Ongoing/Completed switch, then All / Needs action · 2 / Sending / Receiving chips. With five items this is more contr | Move 'Pay to a bank account' into the plus button's menu, or make it a proper outlined button with an icon; remove it from between the filters. / Drop the Sending/Receiving chips (or put them behind a filter icon); keep Ongoing/Completed and 'Needs action'. |
| tab_profile | 2 | 2 | 1 | 2 | Two navy cards stacked at the top ('Business tools · Autopilot' and the Guest identity card) compete; the promo sits above the user's own identity. / The identity card holds 9 pieces of information: name, 'Legal name · from NIN' chip, 'Preview account', 'Sample data', trust ring '92 TRUST', and four | Move 'Business tools · Autopilot' below the identity card, or into the 'Grow with Cleer' list as one row named 'Tools for sellers'. / Cut the identity card to: photo, name, one line of status. Show only chips that need action ('Add your email', 'Add your bank'); drop 'Preview mode', |
| sc_levels | 4 | 3 | 3 | 4 | Benefit chips look identical (pale mint) on unlocked, current and locked levels, so colour does not show what the user already has. / Medal icons do not match level names: Bronze is green, Gold is mint, Platinum is navy; none look bronze, gold or platinum. | Grey out chips on locked levels (Gold, Platinum) and keep mint only for benefits the user has. / Collapse Bronze and Platinum to one line each; expand only the current level and the next one. |
| sc_notifs | 4 | 3 | 4 | 3 | The WhatsApp row shows only a grey icon and '...' with no status and no button, so the user cannot tell whether it is connected or how to connect. / 'Push notifications' is technical; 'SMS' is the only label without the word 'notifications'. | Give the WhatsApp row a clear state and action: 'WhatsApp - Not connected' with a 'Connect' button. / Rename: 'Push notifications' to 'Alerts on this phone', 'Email notifications' to 'Email', 'SMS' to 'Text message (SMS)'. |
| sc_security | 4 | 3 | 3 | 3 | Email row has three competing elements for one action: 'Add Email' underlined link, a solid red italic 'Not Added' pill, and a chevron. Red is used fo / 'Contact support to edit your details' is plain text in a grey box with no way to tap through to support. | Make the email row one control: 'Email address - Add email >' in blue; remove the red 'Not Added' pill. / Turn the note into a link: 'Need to change your name or phone? Chat with us'. |
| sc_payout | 4 | 2 | 4 | 3 | The screen failed to load: it shows 'Something went wrong on our side... tell support: CLR-500-IE6C' instead of the bank account form. / Title 'Payout Destination' and subtitle 'Where released funds will be sent after a successful agreement' are jargon. | Fix the underlying load error on this screen (it also appears on the support chat). / Rename the title to 'Your bank account' and the subtitle to 'We send your money here when a deal is done.' |
| sc_wallet | 5 | 3 | 4 | 5 | 'No payout bank selected' sits alone under the main button in small grey text; it is unrelated to being notified and reads like an error with no actio / 'Coming soon' is said twice at the top (header subtitle and chip in the navy card). | Remove 'No payout bank selected' from this screen, or make it a link 'Add your bank account'. / Remove the header subtitle 'Coming soon'; keep the chip. |
| sc_referrals | 4 | 4 | 5 | 1 | Only a loading spinner is shown; the content never appeared in this capture, so nothing can be done. / No message with the spinner, so a slow phone shows an empty page with no reassurance. | Show the page layout straight away with placeholder shapes and the share buttons enabled, rather than a bare spinner. / After a few seconds show 'Still loading... check your network' with a 'Try again' button. |
| referrals-clean-mobile | 3 | 3 | 3 | 3 | 'Withdraw to bank' is the largest button while earnings are N0; it is a muddy teal with pale mint text that looks disabled and is hard to read. / 'How it works' is a slightly darker mint button on a mint card; its edge barely shows. | Hide or disable 'Withdraw to bank' until there is money; when shown, use navy with white text. / Make 'Share on WhatsApp' the one main full-width button; keep 'Copy' beside the code and put Instagram, X and others behind 'More'. |
| sc_statements | 4 | 3 | 3 | 3 | The toggle looks ON (green) while its title is greyed out and the helper says 'Add an email in Profile to turn this on': the control contradicts its o / This toggle is a different style (dark green track, white knob) from the Notifications toggles (mint track, navy knob). | Show the toggle OFF and disabled until an email exists, and make the helper a link: 'Add your email to get this'. / Use the same toggle component as Notifications. |
| sc_receipt | 4 | 5 | 5 | 1 | Only a spinner is visible; the receipt never rendered in this capture. / No back button, no loading text, and no fallback if loading fails. | Show the receipt outline (placeholder rows) while loading. / Add a back arrow and, after a few seconds, 'Still loading... Try again'. |
| sc_support | 3 | 3 | 4 | 3 | A red error banner ('Something went wrong on our side... CLR-500-IE6C') sits directly under a header that claims 'replies instantly'. / The 'Human' button label is abrupt and unclear. | Fix the load error (same code as the Payout screen). While it fails, hide 'replies instantly' and say 'Ava is not available right now. Talk to a perso / Rename 'Human' to 'Talk to a person'. |
| sc_kyb | 4 | 3 | 5 | 5 | Jargon in the hero: 'storefront', 'account limit', 'payouts to a business account'; one long sentence with three benefits. / Option sublines assume knowledge: 'Sole proprietor or partnership · BN number', 'Ltd, LLC or PLC · RC number'. The screen never mentions the CAC certi | Hero as three short ticks: 'A Registered business badge on your shop', 'Sell up to N20m', 'Get paid into your business bank account'. / Options: 'Registered business name - you have a BN number on your CAC certificate' and 'Registered company - you have an RC number on your CAC certifi |
| sc_verify_link | 3 | 4 | 3 | 3 | The page title is 'Scam Shield' and a card on the page is also titled 'Scam Shield' with a chevron, so it appears to link to itself. / The screen has no brand colour: the only button is disabled grey and the cards have black outlines, so the page looks unfinished and the main action l | Title the page 'Check a link' everywhere; rename the inner card 'More ways to stay safe'. / Give the button an enabled-looking navy style with the hint 'Paste a link first', or add a 'Paste' button that fills the box and checks in one tap. |
| wa_connect_screen | 4 | 4 | 4 | 5 | The dark green card and button are outside the navy/mint brand palette; it reads as WhatsApp, but the Cleer main button is suddenly dark green instead / The four benefits take the top half and push the actual question and button down. | Put the question and Connect button first; shrink the benefits to two lines below. / Reword the fourth line: 'To pay or approve money, we always open Cleer and ask for your PIN.' |
| wa_settings_card | 4 | 4 | 4 | 5 | The button says 'Open WhatsApp', which describes the mechanism, not the result (connecting Cleer to WhatsApp). / Same benefit wording issue as the connect screen: 'Paying and releasing money always opens Cleer, behind your PIN'. | Button: 'Connect WhatsApp'. / Cut to two benefits: 'See your deals and get updates on WhatsApp' and 'Money only moves inside Cleer, with your PIN'. |
| wa_notifications_linked | 4 | 3 | 4 | 4 | 'Push notifications' is technical; 'SMS' is labelled differently from the other two rows. / The intro's second sentence ('Sign-in codes and essential security notices are handled separately') is abstract. | Rename as on the unlinked screen: 'Alerts on this phone', 'Email', 'Text message (SMS)'. / Intro: 'Choose how we tell you about your deals. We always send login codes and safety alerts.' |
| preview_out | 3 | 3 | 4 | 2 | Two full-width mint buttons of equal weight sit one under the other: 'Continue with this number' (inside the navy card) and 'Log in to view agreement' / The heading in the navy card reads 'This agreement is locked to' and ends there: the phone number or name is missing. | Keep one main button: 'Continue with 080•• ••• 4567'. Make the other a text link: 'Use a different number' or 'I already have an account - log in'. / Complete the sentence: 'This is for the phone number ending 4567'. |

### create, accept and pay an agreement

Repeating problems:

- One fee has several names: 'Gateway fee 2%', 'Your share of fee', 'Your share of the payment fee', 'Payment fee (2%)', plus a separate 'Cleer service fee: Free'. Use 'Payment fee (2%)' everywhere and drop the 'Free' line.
- Escrow jargon repeats on money screens: 'release', 'on release', 'secured in escrow', 'payout bank', 'Agreement amount', 'Recipient'. Replace with 'after the buyer confirms delivery', 'Cleer is holding the money', 'your bank account', 'Item price', 'Seller'.
- The other person changes name within a screen ('Sending to', 'Recipient', 'Seller'), and the product is called 'Send funds', 'agreement' and 'payment link' in turn.
- The simple breakdown (Item, Delivery, Payment fee, You pay) is clear, but the Send funds review and the seller link page use heavier versions with repeated amounts and zero-value lines. Standardise on the simple one.
- Several screens have no visible main action, or a disabled grey button with no hint of what is missing: Send funds step 1, abroad step 1 (no button in the full page), the seller link page (button below the fold), trusted person, both dead-link pages.
- Optional extras compete with the main action: outlined 'See delivery prices' and 'Offer courier delivery' buttons as large as the primary, the perishable toggle, and eight equal buttons on the Pay via Cleer guide.

| Screen | Colour | Plain words | Density | Next step | Main problems | Suggested change |
|---|---|---|---|---|---|---|
| cr1 | 4 | 3 | 4 | 3 | The two cards at the top (Physical goods / Services & work) have no question above them, so it is not clear they are a choice you must make, and neith / The 'Gateway fee 2%' pill under the amount is jargon; a market seller will not know what a gateway is. | Add a label above the cards: 'What are you paying for?', and show the chosen card with a navy border and tick. / Rename the cards 'Goods' (subtitle 'Phone, clothes, food') and 'Work or service' (subtitle 'Repairs, tailoring, design'). |
| cr1b | 4 | 3 | 4 | 3 | The screenshot is the same as cr1.png: no category selected, amount 0, empty phone field. Whatever state it was meant to show (bank account option, or / All problems listed for cr1.png apply: unlabelled category cards, the 'Gateway fee' wording, truncated subtitles, unexplained disabled button. | Re-capture this screen in its intended state, for example after tapping 'Use a bank account instead'. / Apply the cr1.png wording changes. |
| cr2 | 4 | 3 | 4 | 3 | The header still reads '1 of 3' and the content is identical to cr1.png, so step 2 (what it is for, when it is expected) was not captured and cannot b / Same as cr1.png: truncated card subtitles and a low-contrast disabled button label. | Re-capture after filling the amount and phone number so step 2 actually renders. / Apply the cr1.png wording changes. |
| review_send | 3 | 2 | 2 | 4 | 'Release / One-time' in the summary card means nothing to a first-time user. / 'Who covers the 2% gateway fee?' with options 'Me / Split 50/50 / Recipient' uses the jargon 'gateway' and 'Recipient'. | Replace the 'Release / One-time' row with 'Paid to seller: All at once, after you confirm', or remove the row when it is the default. / Rename the fee question 'Who pays the 2% payment fee?' with options 'Me', 'Half each', 'The seller'. |
| send-funds-courier | 4 | 4 | 3 | 4 | The focused 'State' field label is mint green on a near-white background, which is very hard to read. It is also the only place mint is used as text. / Courier subtitle 'Next day · About 1 day' says the same thing twice. | Make the focused field label navy, not mint. / Courier subtitle: 'Arrives next day'. |
| ab1 | 3 | 3 | 3 | 2 | The blue info box is titled 'Checking availability...' but the text under it says 'We couldn't check verification options. Please retry.' It claims to / The info box says 'Please retry' but offers only 'Log in' and 'Contact support'. There is no retry button. | When the check fails, show one amber box: 'We could not load your options. Check your internet and try again.' with a 'Try again' button. Remove 'Chec / Put the available choice (SMS) first and pre-select it. Hide choices that are not available, or collapse them into one grey line: 'Email and WhatsApp |
| ab4 | 4 | 3 | 4 | 2 | All eight 'Popular' bank chips show solid black bars instead of bank names, so they cannot be read. / The bottom button's label is also grey bars on a grey fill, so the main action cannot be read. | Heading: 'Confirm your Nigerian bank account'. / Body: 'Send 50 naira from a bank account in your own name. We check the name matches yours, then send the 50 naira straight back.' |
| ab4b | 4 | 3 | 3 | 2 | Two messages say the same thing back to back: the red box ('Something went wrong on our side. Please try again...') and the grey line under it ('We co / The red box says 'Please try again' but there is no 'Try again' button. The only actions are a 'Do this later' link and a disabled grey button at the | Merge into one message: 'We could not start the bank check. This is our fault, not yours. Try again, or do it later from your profile.' / Give it two buttons: 'Try again' (navy) and 'Do this later' (text link). |
| ab5 | 4 | 2 | 1 | 3 | The screen has two jobs: set up Face ID, and read six account rules. The list of six items with two-line explanations buries the single action. / Jargon throughout: 'Face ID replaces SMS for log-in and releases', 'Needed before your first release', 'YOUR DIASPORA ACCOUNT', 'CAC business registra | Keep only the heading, one sentence and the action on this screen. Move the six rules to a separate 'How your account works' page or the profile, show / Heading: 'Protect your account on this phone'. Body: 'Use your face or fingerprint to log in and to approve payments, so you do not need an SMS code.' |
| abroad-details-mobile | 3 | 3 | 2 | 1 | There is no main button anywhere on the full page. It ends with a collapsed 'You'll need' row. / Same contradiction as ab1.png: the box is titled 'Checking availability...' while its text says the check failed and asks to retry, with no retry butt | Add a pinned navy or mint button: 'Send my code'. / Show only working code choices. If only SMS works, drop the chooser and say 'We will text a code to this number.' |
| link_preview | 4 | 4 | 5 | 5 | This is a good screen: one job, one large mint button, the phone number is large, and the trust banner is clear. / 'Trust 92 · 34 completed' under the name: a first-time user does not know what 'Trust 92' is out of, or what was completed. | Under the name: '34 safe deals done on Cleer', and drop the score, or show 'Trust score 92 out of 100'. / Sentence: 'wants to pay you for goods, about 1.1m to 1.2m.' |
| link_full | 4 | 2 | 2 | 2 | Jargon in the detail rows: 'Funds: Already secured in escrow', 'Paid out to: Your payout bank on release', 'You receive on release', 'Choose your payo / The amount 1,150,000 appears three times (header, 'Agreement amount', 'You receive on release') plus 'Buyer pays 1,173,000'. That is four big numbers | Top card rows: 'Deliver by: Mon, 2 Nov 2026' and 'Money: Tunde has already paid. Cleer is holding it for you.' Remove 'Paid out to' and 'Category'. / Collapse the breakdown to one line under the amount: 'You get 1,150,000 after the buyer confirms. No fee for you.' with a 'See details' link. |
| sc_accept | 4 | 1 | 5 | 1 | The capture shows only a spinner, so the accept screen itself could not be reviewed. / There are no words, no header, no back or close button. A user on a slow network sees a blank page and cannot tell what is happening or how to leave. | Re-capture after the data has loaded. / While loading, keep the header with a back or close button and add the text 'Opening your agreement...' under the spinner. |
| accept-parcel | 4 | 4 | 5 | 4 | The 'No, change the weight' button is broken: its text wraps to two lines, is left-aligned hard against the left border with no padding, and the butto / 'about 3.5 kg' is hard to judge, since most sellers do not weigh parcels. | Stack the buttons full width: 'Yes, that's right' (mint) on top, 'No, change the size' (outline) under it, both with centred text. / Text: 'The buyer paid for a medium parcel (about 3.5 kg). A rider will collect it from: 12 Allen Avenue, Ikeja. Is this correct?' with a 'Change addre |
| breakdown-buyer-delivery | 5 | 5 | 5 | 3 | This is good: four plain lines and one large total. It is the clearest money summary in the group. / The row labels ('Item', 'Delivery', 'Payment fee (2%)') are mid-grey and lighter in weight than the values. They will fade in bright light. | Use exactly this layout and these words on the Send funds review screen and the seller's link page, in place of the navy card and the 'Agreement amoun / Darken the row labels one step. |
| sc_payment_links | 5 | 3 | 5 | 4 | The screen shows only the error, so the Payment links list itself could not be reviewed. / The message 'Something went wrong on our side. Please try again. If it keeps happening, tell support: CLR-500-GI8S' runs the code into the sentence, a | Message: 'We could not load your payment links. This is our fault. Please try again.' / Under the button add a small line 'Code for support: CLR-500-GI8S' and a 'Chat with support' link. |
| pay_guide | 4 | 2 | 1 | 2 | Six cards and eight equal-weight outlined buttons on one long page, with no single main action. / The order suits developers, not market sellers. Card 1 is website code ('WordPress (Custom HTML block), Shopify (Custom liquid), Wix (Embed code), Squ | Reorder: 1 WhatsApp, 2 Instagram, TikTok and X, 3 Flyers and shop counter (QR), 4 Facebook and Instagram ads. Put website and email code behind one co / Give each card one button: 'Share on WhatsApp', 'Copy my link', 'Show my QR code', 'Copy link for ads'. |
| sc_trusted | 3 | 3 | 3 | 2 | The five relationship chips under 'They are your' show black bars instead of words, so the choice cannot be read. / The two 'on' toggles look different: the first has a white knob, the second a navy knob. The green is a darker green than the brand mint. | Title: 'Someone to collect it for you'. Body: 'They collect the iPhone 15 Pro Max, check it, and give the rider the code. You still decide when the se / Label the chips group 'Who are they to you?' with plain chips: 'Family', 'Friend', 'Staff', 'Agent', 'Other'. |
| pub_a_ZZZZZZ | 4 | 3 | 5 | 2 | The top banner still says 'You're on testing.cleerpayments.com · genuine link' with a green tick, while the page says the link is not available. A use / 'It may have been cancelled, revoked or typed incorrectly': 'revoked' is jargon, and the sentence gives no advice. | When the link is invalid, change the banner to 'You're on cleerpayments.com' and drop the words 'genuine link'. / Text: 'We cannot find this link. It may have been cancelled, or a letter may be wrong. Ask the person who sent it to send it again.' |
| pub_p_nobody_nothing | 3 | 3 | 4 | 1 | The page is almost empty: the raw URL 'testing.cleerpayments.com/p/nobody/nothing' at the top and one small line, 'This link is no longer active', in  / No Cleer logo, no genuine-site banner, no icon, no explanation and no button. It looks broken or fake, which is bad for a payments brand. | Reuse the layout of the agreement-link error page: Cleer header, icon, heading, one sentence, one button. / Heading: 'We cannot find this payment link'. Text: 'The seller may have closed it, or a letter may be wrong. Ask the seller to send the link again. Do |

### agreement details, cancel, dispute, chat

Repeating problems:

- The note 'It's on its way, so cancelling now needs a dispute: tap Problem.' appears in the wrong states (already in dispute in det_a5, completed in det_a6) and names a button, 'Problem', that exists on none of these screens. The real labels are 'Report issue', 'Something wrong? Report a problem' and 'Dispute'.
- One action carries several names: Report issue / Report a problem / Dispute / Problem / Issue reported, and Cancel agreement / Ask to cancel / Cancel & refund. Pick one name for each ('Report a problem', 'Cancel and get my money back').
- Money jargon runs through every details screen: escrow, release funds, funds secured, funds held, verified payout bank, Expected Release Date, Payer. Plainer: 'Cleer is keeping your money safe', 'Pay the seller', 'Seller is paid on'.
- The details screen stacks every block in one long scroll (status card, cancel, track, receipt, timeline, details table). The 'Agreement Details' table and most of the timeline could sit behind a tap, leaving one status sentence and one main button.
- The timeline is not state-aware: 'Waiting on you' shows on steps that are still in the future or already ticked, cancelled deals list steps that will never happen, and seller names are cut to the first word ('Funds released to Studio').
- The header does not change with the state: 'You pay ...' stays on paid and cancelled deals, and the green '88' score has no label anywhere.

| Screen | Colour | Plain words | Density | Next step | Main problems | Suggested change |
|---|---|---|---|---|---|---|
| det_a1 | 2 | 2 | 1 | 3 | Problem: the screen holds about 11 separate blocks (header, deadline, reminders, checklist, three 'Can't check it yet?' options, two buttons, warning  / Problem: the peach card holds four jobs (deadline, reminder chips, checklist, three escape options) before the Release funds button. | Keep above the fold only: the deadline in one line ('Check your phone before 6:28am tomorrow, 8 hours left'), the two buttons, and the warning sentenc / Show one time only, in the user's own time zone, and drop '(Lagos)' and the second line. |
| det_a2 | 4 | 3 | 4 | 5 | Problem: the header amount is 320,000 but the button says 'Pay 326,400'; nothing visible explains the extra 6,400. / Problem: 'escrow' and 'pay to lock it in' are both on screen and are not plain words. | Card text: 'Studio Lumen said yes. Pay now to start the job. Cleer keeps your money safe until you say the work is done.' and 'Pay before [day, time]' / Add one line under the button: 'N320,000 for the job + N6,400 Cleer fee'. |
| det_a3 | 4 | 3 | 3 | 3 | Problem: two cancel entries are stacked: the red link 'Ask to cancel' and the card 'Cancel & refund: What you can do now, and what you'd get back'. / Problem: the card says 'No action needed from you right now' and is followed by three actions, two of them about cancelling and marked in red. | Keep one cancel entry: the 'Cancel & refund' row, renamed 'Cancel and get my money back'. Remove 'Ask to cancel'. / Status card: 'Emeka is doing the work. Nothing for you to do now. We will tell you when he says it is finished.' |
| det_a4 | 3 | 3 | 2 | 4 | Problem: the grey card says 'Waiting on Guest' and 'the moment Guest accepts the agreement' while the rest of the screen names Folake Adebayo. / Problem: the same message appears three times: 'Waiting on Guest', 'Waiting for Folake Adebayo', 'Waiting for Folake to accept'. | Merge into one card: 'Waiting for Folake to say yes. Sent 30 Nov, 2:58 PM' with 'Remind Folake' and 'Copy link'. Delete the grey card and the raw link / Move 'Cancel agreement' below that card. |
| det_a5 | 3 | 2 | 3 | 2 | Problem: the note 'It's on its way, so cancelling now needs a dispute: tap Problem.' is shown while a dispute is already open, and no button is named  / Problem: the key button is an outlined button labelled only 'Dispute', placed below Cancel & refund and Track transaction. | Make one main card at the top: 'You reported a problem. Cleer is checking. Your N62,500 is safe and nobody gets it until we decide.' with one filled b / Remove the 'tap Problem' note in this state. |
| det_a6 | 5 | 3 | 4 | 3 | Problem: the note 'It's on its way, so cancelling now needs a dispute: tap Problem.' appears on a finished deal and names a button that does not exist / Problem: the header still says 'You pay Bisi Lawal' although the status is Released. | Replace the note with a green card: 'Done. Bisi Lawal was paid N48,000 on 18 Nov.' / Header: 'You paid Bisi Lawal'; status pill 'Paid to seller'. |
| det_a7 | 4 | 3 | 4 | 3 | Problem: the card says 'If you paid, your refund status shows below' but nothing in the visible screen shows a refund status. The capture is one scree / Problem: the timeline puts 'Agreement cancelled' first, then lists five steps that will never happen, including 'Approve the work / Waiting on you' an | Card: 'This agreement was cancelled on 12 Nov. You did not pay, so nothing is owed.' or 'Your N25,000 was sent back to you on [date].' / Show only the steps that happened, ending with 'Cancelled'; remove the future steps. |
| cx_a1 | 3 | 2 | 4 | 1 | Problem: the only content is 'It's on its way, so cancelling now needs a dispute: tap Problem.' and there is nothing to tap. / Problem: 'needs a dispute' is jargon and the sentence points to a button called 'Problem' that is not on this screen. | Replace with a tappable row: 'The item has been sent. To cancel, tell us what is wrong' with a 'Report a problem' button next to it. / Use dark text for the sentence. |
| cx_a2 | 5 | 3 | 5 | 5 | Problem (a positive note): this is a good block, with one clear mint button carrying the amount and cancel clearly secondary. / Problem: 'escrow' and 'pay to lock it in' are not plain. | 'Seller said yes. Pay now to start.' and 'Cleer keeps your money safe until you get what you paid for.' / 'Pay before [day, time]'. |
| cx_a3 | 4 | 3 | 5 | 3 | Problem: 'Ask to cancel' does not say who is asked or what happens to the money. / Problem: it looks like plain text with no border or fill, so it may not read as tappable. | Make it a row with a subtitle: 'Ask Emeka to cancel. If he agrees, your money comes back to you.' / Give it a border or chevron so it looks tappable. |
| sc_dispute | 4 | 2 | 5 | 1 | Problem: only a spinner is shown, so the content cannot be reviewed. / Problem: no back arrow is visible next to the title. | Title: 'Report a problem' (or 'Your problem report'). / Add a back arrow, and 'Loading…' under the spinner. |
| sc_chat | 5 | 3 | 5 | 2 | Problem: the centre text says 'Chat opens after both parties accept the agreement.' while the message box, camera icon and send button are still shown / Problem: there is no button for what to do instead and no back arrow in the header. | When locked, hide the message bar and show: 'You can chat once Chioma says yes to the agreement.' with a 'Back to agreement' button. / Banner: 'Only pay inside Cleer. We keep this chat and can use it if there is a problem.' |

### delivery and tracking

Repeating problems:

- Jargon repeats across the group: 'escrow', 'waybill', 'dispute', 'releases the money', 'handover code', 'in transit', 'USSD', 'IMEI'. Suggested house words: 'held safely by Cleer', 'tracking number' or 'slip number', 'something is wrong', 'gets the money', 'delivery code', 'on the way', 'text message'.
- Up to three complaint routes sit side by side on the tracking screens ('Not arrived yet', 'Report a problem' or 'Problem with it', 'Open a dispute'). Use one 'Something is wrong' button that opens the choices.
- The same fact is repeated on one screen: GIG Logistics four times on delivery.png, the check-before-you-leave instruction four times on track_bus.png, place and time three times and Directions twice on track_meetup.png.
- System labels leak onto user screens: 'Buyer view', 'Live status from GIG Logistics', 'Seller photos + arrival signals', 'Confirmed by buyer & seller check-ins', 'System', '[ref]'.
- All four 'Mark as shipped' screens share a title that does not match the question beneath it ('How are you sending...') or, for In person and My rider, the action taken. The intro line 'safe in escrow. Every step is recorded as proof.' repeats on each.
- Disabled main buttons are mid-grey text on a light grey fill on every form (Confirm bus drop-off, Get prices, Register rider, Mark as shipped, Share meetup, All good · show code). The helper line under them is good and should stay, but the button needs more contrast.

| Screen | Colour | Plain words | Density | Next step | Main problems | Suggested change |
|---|---|---|---|---|---|---|
| delivery | 3 | 2 | 2 | 3 | GIG Logistics is named four times in the top third (chip, 'Tracked by GIG Logistics', row title, row subtitle). / Banner 'Our courier partners confirm delivery automatically' contradicts the handover code card directly below it. | Delete the green banner and the 'Live status from GIG Logistics' chip; keep the navy card only, with one line 'GIG Logistics is carrying it'. / Rename 'In transit' to 'On the way'; 'Waybill GIG-88213451' to 'Tracking number GIG-88213451'; 'Expected Thu 3 Dec, 2:58 PM' to 'Should arrive Thu 3 D |
| sc_delivery | 3 | 2 | 2 | 3 | Pixel-identical to delivery.png: GIG Logistics four times, and the 'confirm delivery automatically' banner contradicts the handover code card. / Jargon all visible: 'Courier-confirmed delivery', 'In transit', 'Waybill', 'handover code', 'starts your check', 'Open a dispute', 'System'. | Apply the same changes as delivery.png: remove the green banner and the 'Live status' chip, rename 'In transit' to 'On the way', 'Waybill' to 'Trackin / One 'Something is wrong' button in place of the three complaint actions. |
| ship_bus | 4 | 3 | 1 | 2 | Too much on one screen: 4 method tiles, 12 bus company chips (counted), 5 fields, 3 upload tiles, 2 notices, 1 button. / The red 'Over N300,000: bus parcels aren't tracked' warning sits at the very bottom after all the inputs; it should come before the seller fills anyth | Split into two steps: step 1 'Which bus?' (company, from park, to park); step 2 'Proof' (plate, slip photo, packing photo). / Show the four most common companies and put the rest behind 'More bus companies'. |
| ship_courier | 5 | 3 | 3 | 3 | Two dropdowns both show only 'State' with nothing to tell pickup state from buyer's state. / 'Safe in escrow' in the intro is jargon. | Group under two small headings: 'Collect from' (address, state, your phone) and 'Deliver to' (address, state, buyer's phone). / Prefill the buyer's address and phone from the order and the seller's pickup address from their profile, leaving only size to pick. |
| ship_meetup | 3 | 3 | 4 | 4 | The three points use a blue info icon, a green tick and an amber warning triangle as bullets although they are steps 1, 2, 3. / 'releases the money to you straight away' is present; 'releases' is mild jargon. | Replace the three coloured icons with plain navy numbers 1, 2, 3. / Shorten the paragraph to 'Tunde picks the place and time.' and keep the three steps. |
| ship_meetup_buyer | 4 | 4 | 3 | 3 | 'Wait up to 15 / 30 / 60 min' does not say who waits or what happens after. / The blue box 'Meet somewhere public...' repeats the subtitle 'Busy, public, with CCTV...'. | Rename 'Wait up to' to 'If one person is late, wait for' and add 'After that the meetup is cancelled' (or whatever really happens). / Remove the blue info box; keep the subtitle as 'Pick a busy public place in the daytime. Never a private home.' |
| ship_rider | 5 | 2 | 2 | 3 | 'Rider's phone' is used twice with different meanings (chip group heading and number field). / 'USSD' appears twice. | Rename the chip heading to 'What kind of phone does the rider have?' with chips 'Smartphone', 'Small phone (no internet)', 'Rider cannot read (we call / Replace 'Rider updates by USSD or SMS. No data needed.' with 'The rider gets a text. No internet needed.' |
| ship_waybill | 5 | 3 | 4 | 4 | 'Waybill number' is jargon, softened by 'From your GIG receipt'. / 'Safe in escrow' and 'dispute' are present. | Rename the field to 'Tracking number' with the hint 'It is on your GIG receipt. Tunde will see it too.' / Rename the link to 'Sending from outside Nigeria?' and place it above the button, or hide it unless relevant. |
| track_bus | 3 | 3 | 3 | 4 | The same instruction appears four times (headline, subtitle, boxed note, white 'You confirm collection yourself' card). / Chip 'Seller photos + arrival signals' is system language; 'Buyer view' means nothing to the buyer. | Keep one instruction: headline 'Your parcel is at Utako Park', one line 'Open it and check it before you leave the park. Take a photo.'; delete the bo / Remove the chip and 'Buyer view'. |
| track_meetup | 3 | 3 | 1 | 3 | Three jobs on one screen (check in, manage the meetup, inspect the item), around 20 tappable things. / Two main actions compete: mint 'I'm here' and 'All good · show code'. | Show one stage at a time. Before arrival: hero with 'I'm here', place, time, Directions, Message. After both check in: replace it with the checklist a / Move 'Add to calendar', 'Reschedule' and the running-late chips behind one 'Change or I'm late' link. |
| offer-courier | 4 | 4 | 4 | 5 | Focused label 'Packed weight (kg)' is mint on near-white and low contrast. / Focused field mixes mint label and cursor with a slate blue border. | Make the focused label and border navy. / Offer size choices next to weight: 'Small (nylon bag)', 'Medium (shoe box)', 'Large (carton)', or 'I know the weight'. |
| buy-delivery-prices | 4 | 4 | 3 | 5 | Courier subtitles repeat: 'Next day · About 1 day' and 'Same day · Same day'. / Focused 'State' label is mint on near-white, low contrast. | Courier rows: 'Fez Delivery · arrives tomorrow' and 'Kwik · arrives today'. / Note: 'The delivery price will not change. If no courier is used, you get the N2,500 back.' |
| rider-link-whatsapp | 4 | 4 | 4 | 4 | Button order is wrong: 'Close' sits right-aligned between 'Send on WhatsApp' and 'Copy link', with a large empty gap above it. 'Copy link' appears aft / The 'Send on WhatsApp' icon is a generic message bubble, not something that reads as WhatsApp. | Order the actions: 'Send on WhatsApp' (mint), 'Copy link' (outline) directly under it, then 'Close' as a centred text link at the bottom. / Title: 'Link sent to the rider'. Body: 'We sent the rider a text. Send it on WhatsApp too so they see it fast. The link works for 2 days.' |
| pub_pod_ZZZZZZ | 5 | 3 | 5 | 3 | No Cleer logo or name mark, so a rider or buyer arriving from a text cannot tell whose page this is or whether it is safe. / 'Verify a different link' is unclear: it does not say what verifying means or what opens when tapped. | Add the Cleer logo at the top and a simple icon above the heading. / Heading: 'This link does not work any more'. Body: 'Ask the person who sent it for a new link.' |

### shop, find a product, scam shield

Repeating problems:

- 'Escrow' is on almost every screen ('Pay into Cleer escrow', 'Buy with escrow', 'In escrow', 'Paid into escrow', 'Your money stays in escrow') and is never explained. Replace with 'Cleer holds your money until you get your order' and 'Buy safely'.
- Other repeated jargon: 'Trust 92' / 'Trust score', 'Disputes lost', 'CAC registered', 'BN', 'NIN or BVN', 'Payout', 'release', 'off-app', 'handle', 'OTP', 'Funds secured', 'Checkouts started'. Plainer: 'Complaints lost', 'Registered business', 'bank account in your name', 'outside Cleer', 'shop name', 'Money received'.
- The same thing has several names: shop / store / storefront; product / listing; sales / deals / orders / transactions / completed; badge views / badge visits. Pick one of each (shop, product, sales, views) and use it everywhere.
- The shop link is written four ways: cleerpayments.com/s/ada-styles, cleerpayments.com/s/tunde, cleerpayments.com/tunde and cleer.ng/tunde, and it often breaks across two lines. In an anti-scam product the address must be identical everywhere and never wrap.
- Two or three designs exist for the same screen: store_shop.png versus real_store.png and store_owner_shop.png; sc_badge.png versus badge_story.png; pub_verify_link.png is in an older grey style with no brand colour. Headers are inconsistent too: some screens have a boxed back arrow, some none, and 'Scam shield' versus 'Scam Shie
- Too many chip colours on the shop header: green 'ID verified', blue 'CAC registered', purple 'Trust', grey 'Silver seller', amber 'Replies in ~5 min', red 'Trust 54'. Purple is outside the palette, and amber and red are status colours used for decoration. Use one neutral chip, with green only for 'ID checked'.

| Screen | Colour | Plain words | Density | Next step | Main problems | Suggested change |
|---|---|---|---|---|---|---|
| sc_storefront | 4 | 3 | 5 | 1 | Nothing but the title 'My storefront' and a mint spinner in the middle; no words say what is happening or how long it will take. / No back arrow in the header, so a user on a slow network is stuck with no way out. | Add a line under the spinner: 'Opening your shop...', and after about 8 seconds show 'This is taking long. Check your network.' with a 'Try again' but / Add the same boxed back arrow used on 'Find a product' and 'Scam shield'. |
| real_store | 3 | 2 | 2 | 3 | The green banner 'Pay into Cleer escrow. The seller only gets paid after you confirm delivery.' speaks to a buyer, but this is the seller's own 'Mine' / 'Last 30 days' card: the first tile says 'Store views · all time', which contradicts the card title. | Hide the buyer banner in 'Mine' view, or reword for the seller: 'Buyers pay Cleer first. You get the money when they confirm delivery.' / Rename tiles: 'People who viewed your shop', 'Started to pay', 'Paid'. Fix or drop 'all time'. |
| store_shop | 3 | 3 | 2 | 3 | Three unlabelled icons at top right (location pin, badge, share); a first-time user cannot guess the pin or the badge. / Seven numbers in two rows before any product: Sales, Rating, Reviews, Disputes lost, Store views, 'Orders · 30 days', 'Paid · 30 days'. 'Sales 34' nex | Give the header icons words, or move them into one 'Share my shop' menu. / Keep four stats (Sales, Rating, Views, Paid orders) and move the rest behind 'See more numbers'. |
| store_owner_shop | 2 | 2 | 1 | 2 | Five chips in five colours under the shop name (green 'ID verified', blue 'CAC registered', purple 'Trust 92', grey 'Silver seller', amber 'Replies in / Product photo backgrounds are light blue, grey, mint, peach and pink with no meaning; the pink charger tile looks like an error. | Use one neutral chip style and at most three chips: 'ID checked', 'Registered business', 'Replies fast'. Move 'Trust 92' and 'Silver seller' into Abou / Use one photo background (light grey) for every product; show stock state only with the pill. |
| store_buyer | 3 | 3 | 2 | 4 | Navy 'Buy safely' on every card competes with a mint 'Pay any amount' in the bottom bar: two different colours for 'pay'. / 'Pay any amount' does not say what it is for. | Rename 'Pay any amount' to 'Pay for something else' or 'Pay Tunde another amount', as an outline button so 'Buy safely' stays the one filled action. / Make counts agree: 'Shop 5' and 'All 5'; do not count hidden items in category chips. |
| store_about | 3 | 4 | 3 | 3 | The About content is good but sits below the whole owner header: chips, four stats, banner and the 'This week' card. / 'Business: Tunde's Gadgets · BN 3456789' shows a registration number with no label. | Label the number: 'Registered business · No. BN 3456789'. / Add an 'Edit shop details' button at the top of the tab in 'Mine' view. |
| store_reviews | 3 | 4 | 3 | 3 | Reviews start far down the page, under the same chips, stats, banner and 'This week' card. / Rating appears three times: '4.9 star' in the stats row, 'Reviews 28' on the tab and the big '4.9 / 28 reviews' block. | Hide the 'This week' card and banner on this tab. / Change 'Verified purchase via Cleer' to 'Bought through Cleer'. |
| store_locked | 3 | 2 | 3 | 4 | 'Trust 54' is in a red chip: it reads as an error or a bad seller, when the person is only new. / The shop name still carries the green verified tick and 'ID verified' and 'CAC registered' chips while the page says the shop is locked: mixed signals | Make the Trust chip neutral grey: 'Trust score 54 of 100'. / Headline: 'Finish 3 more steps to open your shop'. |
| seller_card | 4 | 3 | 4 | 4 | The link row inside the card shows a solid black bar instead of the link text, so the seller cannot see what they are copying. / '0.9% disputed' is jargon and a percentage; many sellers will not know if it is good or bad. | Fix the link row so the address shows as readable text. / Change '0.9% disputed' to '2 complaints in 214 sales' or 'Complaints: very few'. |
| sc_badge | 4 | 3 | 3 | 4 | No back arrow in the header (badge_story.png has one). / Badge step 3 'You check it, then release' and step 1 'You pay into Cleer escrow' use jargon the buyer will not know. | Add the back arrow. / Badge steps: '1 You pay Cleer, not me', '2 I send your order', '3 You check it, then I get paid'. |
| badge_bio | 5 | 3 | 4 | 5 | Option labels 'SHORT', 'REASSURING', 'WITH TRUST' are abstract; 'With trust' means nothing to a market seller. / The link breaks across lines in two options ('cleer.ng/' then 'tunde'). | Rename options: 'Short', 'Explains more', 'Shows my record'. / Rewrite texts without 'escrow': 'Pay safely with Cleer: cleer.ng/tunde'; 'Pay with Cleer. Your money is kept safe until you get your order. cleer.ng/t |
| badge_story | 4 | 3 | 3 | 5 | On the badge, 'BUY WITH CONFIDENCE' and 'Trust 92 · 34 completed · 0 disputes' are small pale lavender text on navy, hard to read on a phone and worse / Badge steps use 'escrow' and 'release'. | Make the trust line white and larger: '34 safe sales · 0 complaints · Trust score 92'. / Steps: '1 You pay Cleer, not me', '2 I send your order', '3 You check it, then I get paid'. |
| find_idle | 4 | 4 | 4 | 4 | Distance chips ('5 km', '25 km', '50 km', '100 km') are pale grey on white and '10 km' is a washed-out purple-grey; they look disabled and nothing say / '100 km' drops alone onto a second row. | Put the area first as a full-width row: 'Where are you? Choose your area', and only then show distance. / Reduce distance to three choices on one row ('Near me · 5 km', '25 km', 'Anywhere'), hidden until an area is chosen. |
| find_area | 4 | 4 | 3 | 3 | The message 'Choose where to look first' is a black bar at the very bottom, far from the area picker it refers to and easy to miss. / The picker opens in the middle of the page, between a navy 'Search' button above and 'Try' chips and 'How Find works' below, so it is not clear that p | Show the message inside the picker as its heading: 'First, choose your area'. / Make 'Use my current location' a full-width outline button at the top of the picker. |
| find_done | 3 | 3 | 3 | 3 | Button weight is upside down: the protected Cleer seller gets a pale mint 'Buy with escrow' with green text, while the unprotected Google shops get a  / 'Buy with escrow' is jargon; 'Pay via Cleer' does not explain that the shop is not on Cleer and must accept a link first. | Make 'Buy safely' on the Cleer seller card a solid mint or navy full-width button (same words as the shop page), with 'View store' as a text link. / On Google shops make all three actions equal outline buttons and rename 'Pay via Cleer' to 'Ask to pay safely'. |
| pub_nearby | 4 | 4 | 4 | 4 | Distance chips look disabled (pale grey on white) and the selected '10 km' is washed out; nothing explains they need an area first. / '100 km' wraps onto its own row. | Make area the first full-width step: 'Where are you? Choose your area'. / Show three distance choices on one row only after an area is set. |
| shield_alert | 4 | 3 | 3 | 2 | It is not clear whether the two orders ('iPhone 15 Pro Max · #K7P2QX', 'Nike Air Max 90 · #B8QW2N') are the user's real orders or examples; the hero s / 'Keep it on Cleer' and 'Report' look like live buttons but sit inside an example; the small grey footnote 'This is an example...' comes after them. | Label each block 'Example' in a small grey tag at the top of the card. / Add one main button under the hero: 'Check my orders'. |
| shield_check | 4 | 3 | 3 | 3 | The 'Share the free checker · cleerpayments.com/check' row sits between the 'Check reports' button and the result, pushing the answer down. / The biggest button after a scam result is red 'Add my report'; a person who has not been scammed has no other clear step. | Move 'Share the free checker' below the result. / Result text: 'Do not pay this person directly. 7 people reported this number for scams.' |
| shield_prot | 4 | 2 | 3 | 3 | Row titles are jargon-heavy: 'Payouts only to accounts in your name', 'Handover codes and proof on delivery', 'Your PIN before money is released', 'Li / Sub-lines add more: 'recorded proof', 'Releasing funds asks for your Cleer PIN', 'A deal link', 'are flagged'. | Rewrite titles: 'Your money goes only to a bank account in your name', 'Delivery needs the buyer's code', 'Your PIN is needed before money moves', 'Yo / Banner: 'These protections are always on. Nobody can turn them off, even with your phone.' |
| pub_check | 5 | 4 | 5 | 5 | Placeholder 'Phone, account number or @handle' is pale grey on white and uses '@handle'. / 'Check reports' does not say whose reports or what you will get. | Placeholder: 'Phone number, bank account or shop name', in darker grey, with a label above: 'Who do you want to check?' / Button: 'Check for scam reports'. |
| pub_verify_link | 2 | 3 | 3 | 3 | This page does not look like Cleer: grey filled input, flat grey button, different text weight, no boxed back arrow, no navy or mint anywhere. A scam- / Page title is 'Scam Shield' but its job is checking a link, and the first card is also titled 'Scam Shield' and leads somewhere else. | Restyle to match pub_check.png: white input with blue-grey border, navy 'Check link' button, boxed back arrow, same font sizes. / Rename the page 'Check a Cleer link' and the shortcut card 'Check a person or number'. |
| pub_s_no-such-shop | 5 | 4 | 4 | 4 | Two messages contradict each other: the red box says 'Don't pay anyone who sent it to you', then the text below says 'Check the link, or ask the selle / The page says the same thing twice ('Not a Cleer seller' and 'This storefront doesn't exist'). | Merge into one message: 'This shop is not on Cleer. The link may be mistyped or fake. Do not pay until you have checked the seller.' / Keep one navy button, 'Check this seller', and one text link, 'Go to Cleer home'; drop 'Find a product' here. |

### shop growth tab

Repeating problems:

- The Grow tool starts far down the page on every prototype-style screen: shop header, five badges, four stats, green escrow banner, 'This week' card and the navy 'Business tools · Autopilot' banner all come first. On the Grow tab these should collapse to one line.
- The green banner 'Pay into Cleer escrow. Tunde only gets paid after you confirm delivery.' is buyer wording shown in the seller's own 'Mine' view on every screen.
- The sub-tab chip row is clipped at the screen edge on every screen ('fers', 'ts', 'Offe', 'Pay small-s') with no fade or arrow to show it scrolls; with 7 sub-tabs most are hidden. A wrapped grid or a simple list of tools would be easier.
- Too many jobs per sub-tab: Listings holds stock + videos + questions, Offers holds price drop + bundles + promo codes, Share holds share kit + WhatsApp catalogue, Pay small-small holds settings + rules + active plans. Each should be one job per screen.
- Rule boxes use green tick / blue i / amber triangle as bullet decoration, so status colours stop meaning anything. Use plain bullets and keep amber for real warnings.
- The primary action colour is inconsistent: mint on Boost, navy on Offers and Insights, bright WhatsApp green on Warm leads and Share. Pick mint for the one main action per screen.

| Screen | Colour | Plain words | Density | Next step | Main problems | Suggested change |
|---|---|---|---|---|---|---|
| store_grow_boost | 2 | 3 | 2 | 3 | Before the Boost tool starts there are six stacked blocks: shop header card, trust chips, four-number stat row, green escrow banner, This week card wi / The green banner 'Pay into Cleer escrow. Tunde only gets paid after you confirm delivery.' is written for buyers but is showing in the seller's own 'M | On the Grow tab, collapse the header to a single row (shop name + Live state) and drop the stat row, escrow banner and This week card; those belong on / Hide the buyer-facing escrow banner in the seller's own view. |
| store_grow_boost0 | 2 | 3 | 2 | 4 | Same six blocks of shop header, badges, stats, escrow banner, This week card and navy Business tools banner sit above the tool, so the boost form star / The form itself is clear: product chips, 'How long' chips, two result tiles and one mint button 'Boost for N1,500 from wallet'. This part is good. | Strip the header blocks on this tab as for the other Grow screens. / Intro: 'Put one product at the top when buyers search on Cleer. Buyers will see the word Sponsored on it.' |
| store_grow_deposit | 2 | 3 | 1 | 2 | Very heavy screen: header blocks, then a toggle, four deposit chips, three due-date chips, an example panel with two amounts, five rule lines and two  / There is no main action. Settings appear to apply on tap, but nothing says 'Saved'. | Split into two views: 'Settings' (toggle, deposit %, days, example) and 'Buyers paying small-small' (the active plans). Show plans first when there ar / Put the five rules behind one row: 'How it works' that opens on tap; keep only one line visible: 'You send the item only after the buyer has paid ever |
| store_grow_deposit0 | 2 | 3 | 1 | 2 | Identical layout and problems to the 50% state: too many blocks, no save or confirm, rules list always open, active plans mixed with settings. / The example panel updating to N345,000 / N805,000 is helpful and is the best part of the screen, but the two tiles have no 'Buyer pays' label. | Add one line under the chips: 'New settings only apply to new orders.' / Same restructuring as the 50% state: plans first, settings behind a row, rules behind 'How it works'. |
| store_grow_insights | 2 | 2 | 2 | 3 | 'Your sales funnel' is marketing jargon. 'Started checkout', 'Paid into escrow', 'biggest leak', 'warm leads can still be nudged' are all hard for a m / The same numbers are shown twice: 1,284 store views and 14 orders are in the This week card above and again in the funnel. | Rename card to 'How buyers moved this week' with steps: 'Saw your shop', 'Opened a product', 'Started to pay', 'Paid'. / Remove the This week card on this sub-tab (the funnel already covers it), or remove the top funnel row. |
| store_grow_leads | 2 | 2 | 3 | 4 | 'Warm leads' and 'Nudge' are sales jargon. 'Opted out' is also jargon. / With one green 'Nudge on WhatsApp' button left, the next step is clear. This part works well. | Rename tab and title to 'Almost bought' or 'Did not finish paying'. Button: 'Remind on WhatsApp'. States: 'Reminded', 'Does not want reminders', 'Paid / Intro: 'These buyers started to pay but stopped. Cleer reminds them once after 1 hour. You can remind them once a day.' |
| store_grow_leads0 | 2 | 2 | 3 | 4 | Same jargon: 'Warm leads', 'Nudge', 'Opted out'. / Two bright green buttons in a row make the action obvious; this list design is easy to act on. | Rename as for the nudged state: 'Did not finish paying', 'Remind on WhatsApp', 'Reminded', 'Does not want reminders'. / Shorten the button to 'Remind' with the WhatsApp icon so the product and reason fit on the row, or place the button under the text at full width. |
| store_grow_listings | 2 | 3 | 1 | 2 | Three unrelated jobs in one sub-tab: stock (6 rows, 12 plus/minus buttons), videos (3 rows) and questions (3 items). About 20 tappable things and no m / The red badge '1' on the Listings chip does not say which of the three sections needs attention. | Split into three sub-tabs or three rows that open their own screens: 'Stock', 'Videos', 'Questions (1)'. Put the count on the one that needs action. / Use one neutral colour for all product icon tiles (or the product photo); keep red only for sold out. |
| store_grow_listings0 | 2 | 3 | 1 | 2 | The sold-out row is badly cramped: the name '20W charger + cable' wraps to two lines, the red status wraps to three lines ('Sold out · hidden from sho / 'Restock & notify 12' is unclear: it does not say how many units are added or that 12 buyers get a message. It also sits next to a stepper that does t | Put the sold-out row on its own layout: name and 'Sold out. 12 buyers are waiting.' on top, then a full-width button below: 'Add stock and tell 12 buy / Remove the stepper on sold-out rows or remove the button; do not show both. |
| store_grow_more | 4 | 4 | 3 | 2 | The whole sub-tab is five things the seller cannot use. Nothing on it can be tapped to any effect, and a first-time user may tap the cards and think t / The blue notice 'These tools are being built. They'll appear here when they're ready.' already says it; five amber 'COMING SOON' pills repeat it five | Hide this sub-tab until at least one tool is ready, or shrink it to one grey card at the bottom of Grow: 'More tools are coming: reminders for buyers, / If the cards stay, remove the per-card pills, grey the cards out and keep only the one notice. |
| store_grow_offers | 2 | 2 | 1 | 3 | Three tools on one page: Price drop (5 product chips, 4 discount chips, 3 duration chips, preview, button, 4 rules), Bundles (2 bundles, create button / The main button 'Start 10% off for 24h' is navy here, while the main button on Boost is mint. The primary action colour is inconsistent across the Gro | Make Offers a short menu of three rows ('Price drop', 'Sell items together', 'Discount codes'), each opening its own screen. / Use mint for 'Start 10% off for 24h' to match the other main buttons, and reword to 'Start 10% off for 24 hours'. |
| store_grow_offers0 | 2 | 2 | 1 | 2 | Once a drop is live, the big full-width navy button becomes 'End price drop now', a destructive action styled exactly like the start action. A seller  / The product, discount and duration chips still look editable while the drop is running, though the rule below says it cannot be reset or extended. | When live, replace the form with a status card: 'Galaxy S24 is 10% off. 23h 59m left.' and a small outline link 'Stop price drop' that asks to confirm / Disable or hide the chips while a drop is running. |
| store_grow_share | 2 | 3 | 1 | 2 | The format is chosen twice: radio options 'WhatsApp Status / Instagram Story / Square post' and then two big buttons 'WhatsApp Status' and 'Instagram  / Three share buttons compete: green 'WhatsApp Status', navy 'Instagram Story', outline 'Copy product link'. 'Square post' has no button at all. | Remove the two format buttons and keep one mint main button that follows the selected radio: 'Share to WhatsApp Status'. Keep 'Copy product link' as t / Or remove the radios and keep three plain buttons: 'WhatsApp Status', 'Instagram Story', 'Save picture'. |
| store_grow_stock | 4 | 4 | 4 | 4 | This is the clearest screen in the group: one job, big round minus/plus buttons, short plain notes ('Stock goes down by itself when a buyer pays.'). / Product names are cut off: 'iPhone 15 Pro Max · 25...', 'Samsung Galaxy S24 ...', '20W fast charger + ca...'. The cut part is the variant, which is wh | Let product names wrap to two lines instead of cutting them. / Sold-out row: 'Sold out' in red on one line, then a clear tappable row '3 buyers are waiting' with a chevron, or plain grey text if not tappable. |

### business tools

Repeating problems:

- Demo controls sit in the main-button slot in mint ('Try it: ...', 'Restart demo', 'Next update', 'Watch a deal run itself') on Stock, Monthly plans, USDT, Tracking and Autopilot; real actions (add item, share link, add client) are missing. Demo choice tiles ('Saturday came. What happened?', 'What does Zuri do?', 'When the shipme
- Escrow vocabulary everywhere: 'locked', 'paid & locked', 'released', 'still locked', 'escrow', 'payout'. Use one plain set: 'Cleer is keeping the money safe' and 'paid to you'.
- Other repeated jargon: Autopilot, USDT/crypto, Diaspora, Split payouts, batch/lands, pre-order, revisions, watermarked, NIN, disputes, listing, payment link, quote, 'cover to'. Many sentences use the middle dot, arrows and shorthand (48h, 2x, Avg.) instead of full sentences.
- Main-button style is inconsistent: mint on most screens, navy on 'Hold to record', 'Message 128 buyers', 'Approve' and 'Reply', outline on 'Add someone' and 'Invite staff', pale grey for 'Restart demo', and a status bar shaped like a button on the finished job.
- Top-right pills ('Service', 'Freelance', 'Contractor', 'Diaspora buyers', 'What the buyer sees', 'On', 'This week') look tappable but appear to be labels.
- Amber is used for reassurance (5 days to reply, money comes back, Cleer will retry) as well as for warnings, and choice tiles use green/amber/red/blue icons side by side; status colours are drifting into decoration. Avatar tints (peach, blue, green) have no meaning. Three greens (mint, dark green, pale green) appear together on 

| Screen | Colour | Plain words | Density | Next step | Main problems | Suggested change |
|---|---|---|---|---|---|---|
| tools_hub_products | 4 | 3 | 2 | 2 | 16 equal-weight tiles plus banner plus 4 tabs: nothing says where to start (I count 16 tiles, each with a title and subtitle) / 'My storefront' and 'Protected stock buying' use the same shop icon | Show 4 to 6 most used tools (Today, Stock, Customers, Delivery prices, My shop, My books) and put the rest behind 'More tools' / Group tiles under 3 plain headings: 'Sell', 'Deliver', 'Money' |
| tools_today | 4 | 4 | 4 | 4 | '3 deals locked' is jargon; 'locked' can read as blocked / 'Booked 3 riders, cheapest with parcel cover' - 'parcel cover' is unclear | Hero: '3 buyers have paid. 142,000 is safe with Cleer until delivery.' / Button: 'Approve 62,000 order'; second: 'Reply to Kene' |
| tools_auto | 3 | 3 | 2 | 3 | Three greens in one view: mint '8 steps', dark-green 'CLEER' labels and toggles, pale-green icon circles / Nine timeline rows plus six toggles plus a button: a story and a settings page on one screen | Split into two screens: 'What Cleer did' (timeline) and 'What Cleer may do for me' (rules) / Drop the repeated 'CLEER' labels; show only a highlighted 'Your turn' tag on the hand-over row |
| tools_booking | 3 | 3 | 4 | 3 | Six icon colours (green, amber, blue, green, amber, red) on one small screen / 'Saturday came. What happened?' is a demo prompt that a real user with a future booking will not understand | Rules in sentences: 'When you finish the job, you get 80,000.' / 'If the client cancels less than 2 days before, or does not come, you keep 24,000.' / / Rename tiles: 'I did the job', 'Client did not come', 'I cannot come' |
| tools_books | 5 | 4 | 5 | 5 | 'This week' top right looks like a link but has no arrow or chevron to show it can be changed / 'Tax-ready yearly summary builds itself from these records.' is abstract | 'This week' -> chip with a down arrow: 'This week v' / 'Tax-ready yearly summary...' -> 'Your yearly tax record is made from these numbers.' with button 'See it' |
| tools_crypto | 4 | 2 | 3 | 2 | Heavy jargon: 'USDT', 'crypto', 'escrow', 'Diaspora buyers', 'licensed partner', 'price swings', 'released' / Result line is long and technical: '35.20 USDT at 1,480 · converted by partner. Same rules as any Cleer deal: released when Chioma confirms delivery.' | Title: 'Get paid from abroad'; toggle: 'Let buyers abroad pay with digital dollars (USDT)' / Step 3: 'Cleer keeps the naira safe until delivery' / 'You always receive naira.' |
| tools_customers | 5 | 4 | 4 | 4 | 'Message 128 buyers' does not say what is sent or whether it can be checked first / '2x' notation and the quoted 'pre-Christmas' message are slightly technical | Button: 'Write a message to all 128 buyers' (then show preview before sending) / Tip: 'Last December you sold twice as much. Tell your 128 buyers what you have for Christmas.' |
| tools_deliver | 3 | 3 | 4 | 2 | 'What does Zuri do?' with Approves / Asks for changes / Goes silent is a demo simulator; a real freelancer cannot choose what the client does / Bottom action bar is empty: divider line and blank footer with no button | Replace the three tiles with a status line: 'Waiting for Zuri. Nothing for you to do.' and a secondary 'Remind Zuri' button / If this is a demo, label it: 'Demo: choose what the client does' |
| tools_delivery | 5 | 3 | 5 | 3 | 'Cover to 50,000' does not say it is insurance for a lost parcel / 'Autopilot pick' badge is jargon | 'Cover to 50,000' -> 'Pays you up to 50,000 if lost' / 'Autopilot pick' -> 'Cleer's choice' or 'Cheapest' |
| tools_job_done | 4 | 3 | 5 | 4 | 'Released to you', 'still locked', 'Approved · released' (repeated 4 times) are escrow jargon / '0 still locked' is highlighted in mint although it is a nil value | Hero: 'Paid to you' 1,350,000 with 'All paid. Nothing waiting.' / Row status: 'Client agreed · paid' |
| tools_plans | 4 | 3 | 4 | 2 | Only button is 'Restart demo'; no way to add a client or share the plan / Repeated 'locked' wording - but the count is off: 'locked' appears twice in the green box ('765,000 locked', 'All locked') and once more in the intro | Green box: '17 clients paid for this month: 765,000. Cleer keeps it safe and pays you each time a client confirms.' / Amber box: '1 client's payment did not go through. Cleer sent her a new link and will try again tomorrow.' with 'See who' |
| tools_pre | 4 | 3 | 4 | 4 | 'batch', 'lands', 'pre-ordered', 'locked', 'Released to you' are trade/escrow jargon / 'Shipment failed' tile does not say buyers get refunded - a costly tap with no warning | Title line: '24,000 each · arrives in Lagos 12 Dec' / Card: '38 of 50 ordered · 912,000 kept safe' / 'Buyers' money waits with Cleer. You are paid as each wig is delivered.' |
| tools_promote | 4 | 4 | 5 | 4 | 'Post now' does not say where it posts / Intro uses a semicolon and 'Autopilot': 'Ready every morning; post with one tap or let Autopilot do it.' | Button: 'Share to WhatsApp status' (or open a chooser: 'Share this post') / Intro: 'Cleer makes a post from your real sales every morning. Tap to share it.' |
| tools_quote | 5 | 4 | 5 | 5 | Stage chips show only percentages, no naira amounts / Line-item labels are blue-grey and read like links; no visible way to add or edit a line | Stage list as rows: 'At start: 234,000', 'When cabinets are in: 468,000', 'When finished: 468,000' / Add '+ Add item' row and an edit pencil on each line |
| tools_split | 3 | 3 | 4 | 3 | Four different avatar colours carry no meaning / 'Split payouts', 'When a deal is released', 'Example deal released' are jargon | Title: 'Pay my helpers'; intro: 'When the buyer's money is paid out, each helper gets their share straight to their bank.' / Card label: 'Example: a sale of 48,000' |
| tools_staff | 4 | 4 | 5 | 4 | 'Change payout bank' and 'Issue refunds' are finance wording / 'Owner only · needs your face check' is terse | 'Change payout bank' -> 'Change the bank that receives money' / 'Only you. Cleer checks your face first.' / 'Issue refunds' -> 'Give money back to buyers' |
| tools_statement | 5 | 3 | 4 | 5 | Jargon: 'NIN checked', 'Disputes lost', 'Avg. per month', 'PDF', 'Sales statement' / 'Cleer doesn't lend; this helps you get credit elsewhere.' is a compressed sentence with a semicolon | '(NIN checked)' -> '(ID checked)' / 'Disputes lost' -> 'Complaints you lost'; 'Avg. per month' -> 'Each month, about'; 'Deals' -> 'Orders completed' |
| tools_stock | 4 | 4 | 5 | 3 | Mint main button is a demo trigger and still shows after the gown is sold out / 'link paused' / 'The payment link stopped taking orders' assumes the user knows what a payment link is | Banner: 'Blue gown is finished. Buyers cannot pay for it until you add more.' / Status: 'Sold out · buyers cannot order' |
| tools_supplier | 4 | 3 | 4 | 4 | 'release', 'Released to Chidi', 'still locked' are escrow jargon / Button 'Photos received · release 135,000' sends money irreversibly but reads like a status | Button: 'I have seen the photos. Pay Chidi 135,000' / Hero: 'Paid so far 135,000 · 315,000 still safe with Cleer' |
| tools_track | 5 | 4 | 5 | 2 | Mint primary button is 'Restart demo' with a fast-forward icon - a demo control styled as the main action / Small label 'Arriving' sits above 'Rider is here', which contradicts | Remove 'Arriving' in this state, or change to 'Now' / 'At your door · give your code' -> 'Rider is at your door. Tell the rider your 4-number code.' and show the code |
| tools_voice | 5 | 5 | 5 | 5 | Main button is navy here while every other tool screen uses mint for the main action / 'Hold to record' needs a press-and-hold, which is hard for some users and awkward in a browser | Button: 'Tap and speak' (tap to start, tap to stop) in mint for consistency / Label the box 'Example:' |
| tools_voice_done | 5 | 4 | 5 | 4 | Says 'check before posting' but nothing shows how to correct a wrong price or size / Icon-only redo button bottom left has no label | Add 'Edit' beside the price and the title, or 'Tap anything to change it' / Label the redo button 'Record again' |
| tools_warn | 5 | 3 | 3 | 3 | Warning box does not say which buyer it is about; neither row looks selected / Warning text is dense: 'Refused 2 deliveries · 1 false "wrong item" claim rejected by Cleer. Last 60 days.' | Put the warning inside or directly under Kene's row, with a red dot on that row, and title it 'Be careful with Kene Obi' / Text: 'In the last 2 months: refused 2 deliveries, and made 1 false complaint.' |
| i_crypto | 4 | 2 | 5 | 3 | Jargon: 'USDT', 'crypto', 'escrow', 'Diaspora buyers', 'licensed partner', 'price swings' / Main mint button is a demo ('Try it'), not a real action; the real action is the toggle at top | Title: 'Get paid from abroad' / Step 2: 'It is changed to naira at once, at the rate the buyer saw.'; step 3: 'Cleer keeps the naira safe until delivery.' |
| i_deliver | 5 | 3 | 5 | 4 | 'upload your files' area looks like a blank image placeholder, not something to tap (no icon, no border, faint text) / 'Send work for review' is active before any file is added | Upload area: dashed border, upload icon, 'Tap to add your finished work' / Note: 'Zuri sees a copy with your name stamped on it. Zuri gets the clean files only after you are paid.' |
| i_job | 4 | 3 | 4 | 4 | Hero number is a large '0' ('Released to you'); the reassuring number (1,170,000 held) is small / 'Send photos: Start' is ambiguous: 'Start' is the stage name but reads as 'start sending' | Hero: 'Client has paid 1,170,000. Cleer is keeping it for you.' with 'Paid to you so far: 0' below / Button: 'Take photos to get first payment (234,000)' |
| i_plans | 5 | 3 | 5 | 2 | Only action is a demo ('Try it: a new month starts'); no way to add a client, share the plan or create another plan / 'The money is locked and released as you deliver.' is escrow jargon | Intro: 'Clients pay you every month. Cleer keeps the money safe and pays you after each delivery.' / Main button: 'Share this plan with a client'; add '+ New plan' |
| i_stock | 5 | 5 | 5 | 3 | Mint main button is a demo, not a real action / No 'Add item' action visible | Main button: 'Add new item'; demo as link 'See how it works' / Note: 'When a buyer pays, Cleer takes one away for you. You cannot sell the last one twice.' |
| i_track | 5 | 4 | 5 | 3 | 'Next update' is a demo control styled as the main action; meaning unclear to a real user / 'Paid & locked' is jargon | Button for the seller: 'Send this link to buyer'; demo as small link 'Show next step' / 'Paid & locked' -> 'Paid. Money is safe with Cleer.' |
| i_warn | 5 | 4 | 5 | 4 | No instruction to tap a buyer; rows give no hint of which one has reports / Intro says 'this phone number' before any buyer is chosen | Heading: 'Tap a buyer to check them before you send' / Show a small red dot or '3 reports' on Kene's row and 'No reports' on Tola's so the answer is visible without tapping |
## Update, 3 December 2026: integration failures fixed, hidden actions on navy fixed, deployed to testing

Deployed to testing together with two other finished pieces of work in the same folder (the delivery rulebook and the security audit fixes), with your approval:

- Backend: deployed, and the live settings were checked identical before and after.
- Customer web app: jobs 105, then 106.
- Staff console: job 28.
- Outside smoke test: 13 of 13.

### Live journeys after the deploy

| Journey | Result |
|---|---|
| core | 28 of 28 |
| shop | 2 of 2 |
| delivery | 14 of 14 (the rider's "Accept job" now works) |
| rider payments | 9 of 9 |
| delivery fee | 19 of 19 (the script now confirms the staff session first) |
| courier sandbox | 2 pass, 1 skipped: the Shipbubble test account has no balance, so Cleer correctly leaves it out of prices. Top up that sandbox account to test Shipbubble bookings. |
| identity | 3 of 3 (the test sets aside the one existing claim on the sandbox NIN and its verified record, then restores both; a final check confirms they are back unchanged) |
| support | 7 of 7 |
| payout name | 5 of 5 |
| proof files | 4 of 4 |

### Actions hidden by the deep navy

Found by reading every navy surface in the code, then by walking the live site as a buyer and as a seller. The walk tapped every button on 29 signed-in pages and photographed each sheet, dialog and page it opened: 280 photos and 70 distinct navy areas, each checked by measurement and by eye.

Fixed:

- **Cancel sheets:** the "Send request" and confirm buttons had near-black labels on navy.
- **"Log out" on the web side rail:** dark red on navy.
- **Faint outlines on navy:** "I already have an account", "Add money", "Create an account" on the look-around screen, "Share on WhatsApp status" and "Problem with it".
- **Amount pad:** the empty "0" was dark blue on navy.
- **Dark form fields:** error messages, hints and the show-password eye.
- **Navy delivery cards:** the edges of three picture buttons and the "Attach photo evidence" pill.
- **First screen:** "Create an account" could appear with no fill.
- **Loading spinners:** 88 were invisible or faint on light or grey surfaces; they are now navy there and stay mint on navy.
- **Shared rule:** `OnNavy` (packages/cleer_ui) gives anything placed on a navy card readable colours by default. A guard test (`navy_contrast_test.dart`) fails if this comes back.

Also hidden, though not by navy: Ava's floating button sat on top of the main button of bottom sheets ("Add Account", "Got it"), on "Add listing" and the delivery choices, and on buttons at the foot of form pages. Ava now hides while any sheet, dialog or menu is open, and stays off the shop, delivery, account security, notification and payout-bank pages. Confirmed on the live site.

After the deploy, the walk found no remaining action on navy that could not be seen.
