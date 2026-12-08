# Payment and delivery journey walk, 6 December 2026

Written for the owner. This covers what was checked, what was changed, and what still needs a decision.

On testing.cleerpayments.com: backend deployed 19:11 UTC, web job 122. Nothing is committed.

## What was asked

Walk the whole payment and delivery journey. Each step should be clear, short to read, clean, and look like a high-scale fintech app. The logic should be accurate and the colours not deep or dark. Suggest where to enhance and how.

## What was found (before)

- **Too dark.** Nine large surfaces were solid deep navy and one screen was solid dark green.
- **Too much to read.** Several steps needed 150 to 320 words before the main button. Some text appeared twice on one screen.
- **Inconsistent.** The 2% fee had 6 names. The transaction had 6 names. Amounts were written 5 ways. The main button was mint on some steps and navy on others.
- **Wrong or broken.**
  - Five times shown to users were wrong.
  - One promise to buyers was contradicted later.
  - The send screen opened on the wrong tab.
  - A bank transfer that left out the buyer's fee could still fund a deal.

## What changed

### Colour

The rule now: navy is for text, icons and small accents. Cards are white, or light blue for the one "what to do now" card. Each step has one mint main button.

| Surface | Before | Now |
|---|---|---|
| Home summary card | navy with glow, 4 accent colours | white, navy figures |
| Amount keypad | dark full-screen image | light, navy digits |
| Review fee card | navy block | white price card with a light "who pays the fee" switch |
| "Link ready" screen | solid dark green | white, one main button "Share on WhatsApp" |
| Pay screen header | navy strip | light grey strip |
| Deal page header | 236 px navy bar over a dark image | white header, amount in navy text |
| Deal page "next step" card | solid navy | light blue, one mint button |
| Action cards (approve, mark done, photos) | navy with a blurred shape | white with a mint edge |
| Seller's link page | navy "locked to" card | light blue card |
| Tracking card | solid navy | white card |
| Wallet card, dispute card, cancel buttons | navy | light; red only for a destructive confirm |
| Rider web page | navy and near-black blocks, mixed button colours | light, one green button per step |

A test now fails if any of these surfaces paints navy as a background again.

### Less to read (words before the main button, approximate)

| Step | Before | Now |
|---|---|---|
| Deal details step | 150 (220 abroad) | 60 (80 abroad) |
| Review step | 50 | 30 |
| "Link ready" | 35 | 14 |
| Seller's link page before the code | 130 | 47 |
| Seller chooses delivery | 170 | 25 |
| Own-rider form | 320 in 6 cards | 95 in 3 cards |
| Release sheet | 45 | 22 |

Also:
- Duplicated sentences were removed (the import-duty notice and the failed-payment advice).
- The courier's name shows once on tracking, not three times.
- One "Something wrong?" link replaces three separate problem links.
- Releasing money takes two steps, not three.
- The deal page's status line now leads with the state ("Tolu is preparing your item"), not "No action needed".

### One word for each thing (English)

| Thing | Word used now |
|---|---|
| The transaction | deal |
| Holding money | held by Cleer (was "escrow") |
| The 2% fee | Payment fee |
| Paying out | Release money / paid to the seller |
| People | buyer, seller, or the person's name |
| Bank | your bank account |
| Delivery | courier (a company), rider (the seller's own), delivery code, pickup code, Send item |
| Trouble | Report a problem ("dispute" only once one is open) |
| Home tile | Pay someone (was "Send funds") |

About 240 English strings changed, plus the same words in server messages. Amounts now use one format everywhere (₦85,250.50, ₦85,250).

### Logic

1. **Underpaid transfers.** A payment must now cover the deal amount plus the buyer's share of the payment fee before the deal counts as paid. Before, a transfer of the bare amount was accepted and Cleer carried the fee.
2. **Courier price rise.** The seller pays the difference or picks another courier. The "ask the buyer to pay more" button is gone and the server refuses it. The buyer's screen says "This delivery price is fixed for you."
3. **Send screen** opens on the method the seller already chose.
4. **Times corrected:**
   - The rider link lasts 7 days (it said 48 hours).
   - The pay-by line shows the real deadline (it said 48 hours even for abroad deals, which get 72).
   - "The buyer has … to check it" uses the deal's real check time.
   - "Arrives within 2 hours" and "refund within 24h" are gone; neither was guaranteed.
5. **Payout waits.** When a payout waits for the new-bank check or the large-payout check, the seller now gets one notice saying why, and that nothing is needed from them.
6. **Time limits** that were scattered through the code now live in the one rules file.
7. **Gold sellers of services** now get the same shorter check time they already had for goods.
8. **Rider page.** The step bar matches the intro (3 steps). The button that submits the buyer's code says "Confirm delivery".
9. **Courier refusals** show a plain sentence, not the courier's raw text.

## How it was checked

- Backend: 995 tests pass. Customer app: 608 tests pass.
- Every changed screen was rendered to a picture and looked at.
- Live on testing, with temporary buyer and seller accounts (removed afterwards): 18 screens photographed, covering:
  - Home for both people
  - the create step
  - the deal page awaiting payment, paid, delivered, released and cancelled
  - the send-item screen
  - tracking
  - the wallet
  - the seller's link page while signed out
- Automated journeys on testing: see "Journeys" below.

### Not checked live

- **A real card or bank payment, and a real payout.** Testing has no working payment-provider key. Paid deals in the walk were marked paid in the test table.
- **The buyer's "Pay now" card on the live site.** The test deal lacked an acceptance time, so the card did not show. It is covered by an app test and a rendered picture.
- **The rider page on a phone.** It is covered by backend tests and the delivery journey.
- **The three old package-photo cards.** They compile and their colours were fixed, but nobody has looked at them on screen.
- **The USSD pay step.** It was not rendered.

## Small things still to tidy

- An empty gap under the deal page header in some states.
- The status pill says "Pending" while waiting for payment. "Waiting for payment" would be clearer.
- "Choose your payout bank" shows on the seller's link page before they have entered the code.
- The delivery line on the price card says "paid to the courier" even when it is the seller's own rider.
- The floating Ava button can sit over the footer of the pay page when it is opened from the deal page.
- Yoruba, Hausa, Igbo and Pidgin still carry the old wording for every changed string.

## For you to decide

| # | Issue | Suggestion |
|---|---|---|
| 1 | "Held by Cleer" replaces "escrow" everywhere. The money is held through Flutterwave, not by Cleer itself. | Have whoever handles compliance confirm the phrase, or use "held safely until you confirm". |
| 2 | The bank charge for sending a payout is paid by nobody, so by Cleer. | Take a fixed send cost from the seller's payout and show it in "You receive". |
| 3 | Some refunds return the payment fee with no one covering it (seller never accepted, sold out, booking expired). | The seller covers it when it is their fault. Otherwise the refund is less the fee, said up front. |
| 4 | Refunding unused courier money costs Cleer the bank charge. | Set the real cost in the settings. |
| 5 | The 2% and 3.8% fee rates are estimates with no cap. | Confirm Flutterwave's real rates and caps on the live account. |
| 6 | A foreign card used through the normal card option pays 2%; Cleer covers the gap. | Read the card's country from the charge and collect the difference. |
| 7 | Services are paid automatically after the due date with no proof; stages after 72 hours of buyer silence. | Start the timer only after the seller marks the work done. |
| 8 | The 24-hour new-bank hold is promised to everyone but applied only after the ₦50 bank check. | Apply it to every new bank, or change the wording. |
| 9 | No chargeback handling. | Needs a design before launch. |
| 10 | The receipt PDF still says "escrow reference" and "Fee". | Change with the compliance wording in item 1. |

## Journeys

Run on testing after the backend deploy: 69 checks passed and 2 failed, across core, delivery, rider payments, delivery fee and payout name.

- **Core: "Buyer dispute blocks release and assigns seller" failed.** The buyer opens a dispute, but the reply no longer includes who must respond. This arrived with another session's privacy change in the same deploy (each person now reads only their own account record). That session has been told. Disputes were not changed in this pass.
- **Delivery fee: "Send funds: priced while creating the deal…" failed** with "Your account can transact ₦10,000 in total and has ₦5,000 left." The test buyer is an unverified account and ran out of its limit partway through the run. The cause is not confirmed: it may be the test using more of the limit than before, or a real change in how the limit counts. It needs a look before launch.
- The price-rise check now passes under the new rule: the buyer is never asked for more.

## Update, 7 December 2026: "fix all"

On testing: backend 17:38 UTC, web job 123. Tested on this computer first (all suites, a local backend build, and a signed-in walk of the locally built app). Automated journeys on testing after the deploy: **75 passed, 0 failed** (core 28, delivery 14, rider payments 9, delivery fee 19, payout name 5). Both failures from 6 December are gone: the dispute reply was fixed by the session that caused it, and the delivery-fee failure was the test using up an unverified account's limit (the test now verifies its buyer first; no counting fault).

Added in this update:
- **Payout bank charge** taken from the seller's payout (₦10 up to ₦5,000 sent, ₦25 up to ₦50,000, ₦50 above), shown as its own row so "You receive" is what arrives. A payout too small to cover it is held for staff.
- **Fee on refunds:** the seller's doing (declined a paid deal, sold out) means a full refund to the buyer and the fee taken from the seller's next payout. Otherwise the refund is less the payment fee.
- **Services and stages** are no longer paid by date alone. The timer starts when the seller marks the work done; a passed date sends each side one note.
- **New-bank hold** of 24 hours for every payout bank added from 7 December 2026.
- **Unused delivery money** returned to a buyer is net of the bank charge.
- **Screens:** gap under the deal header fixed; status pill says "Waiting for payment / seller / buyer / you"; payout-bank chooser hidden until the deal is open; Ava hidden on the pay page; "On its way" in the timeline; old package cards checked.
- **Languages:** Yoruba, Igbo, Hausa and Pidgin updated to the new wording (about 440 strings each, 98 in Pidgin). Not yet checked by a native speaker.

Judgement calls made, open to change: the bank-charge tier is by the amount sent; the charge also comes off a buyer's share of a split dispute; "sold out" is charged to the seller; the new-bank hold starts from 7 December.

Still open: the compliance check on "held by Cleer"; Flutterwave's real rates and caps; foreign cards through the normal card option; chargebacks; a native-speaker check of the four languages; the own-rider label on the seller's price card (needs the delivery choice added to the link preview); referral withdrawals and the ₦50 bank-check return still carry no bank charge.

## Update, 7 December 2026 (later): "fix all open items"

On testing: backend 21:58 UTC, web job 125 (deployed by the WhatsApp PIN session in one go with its own fix). After the deploy: delivery 14, rider payments 9, delivery fee 19 and payout name 5 journeys all passed, and a live walk of 21 pages (buyer, seller, and the signed-out seller link page) showed no browser errors and no old wording. Tested on this computer first: backend 1,056 tests, app 612, shared packages 46, a local backend build, and a signed-in walk of the locally built app (20 screens, no browser errors).

- **Wording:** "held by Cleer" is now "held safely", and "pay Cleer" is "pay through Cleer", in all five languages and in server messages.
- **Foreign cards:** the rate is 4.8%. A foreign card used through the normal card option is refused and sent for refund; the buyer is told to pay again with "card from outside Nigeria". A card whose country cannot be read is treated as before.
- **Chargebacks (first version):** staff get a case, the payout is held if the money has not gone out, and both sides are told once. A chargeback that cannot be matched to a deal raises an alert.
- **Bank charge:** rewards withdrawals and the ₦50 bank-check return are now net of the charge (₦50 comes back as ₦40).
- **Own-rider label:** the seller's price card says the delivery fee is for their own rider when it is.
- **Languages:** Yoruba, Igbo and Hausa were re-translated almost in full (about 2,200 to 2,500 strings each); Pidgin needed two changes.

Not proven by a real event: the foreign-card check and chargeback handling depend on the names Flutterwave uses in its messages, which could not be confirmed without a working payment key. Translations are still unchecked by a native speaker.

Still open: confirm the 2% and 4.8% rates on the live Flutterwave account; the unused string "We cover the fees on your first deal" conflicts with the no-fee rule.
