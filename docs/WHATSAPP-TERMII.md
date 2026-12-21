# WhatsApp on Termii (testing.cleerpayments.com)

Cleer's WhatsApp runs through Termii on **testing only**. Every setting below is off by default, so a main or production deploy changes nothing.

## What customers can do
- **Sign up in chat** (`WHATSAPP_SIGNUP_ENABLED=true`, testing only): a new number gets *Create my account / I have an account / What is Cleer?*. Steps: first name, last name, optional email, then a review with the Terms link, then a 6-digit code Cognito texts to the number, which they type back. The account is made unverified (`shared/wa-signup.ts`); only the code verifies the phone (never set administratively). The profile comes from the app's own `syncProfile`, called with the new account's own token and a real storage identity id. The number is then connected and the menu shows. 3 sign-ups per number per day; 5 wrong codes stop it and delete the unconfirmed account. No password or PIN in chat: the PIN is set on a Cleer page at the first money step (phase 2). Plan: `docs/WHATSAPP-SIGNUP-PLAN.md` and the full-WhatsApp plan.
- **Secure PIN page** (`WHATSAPP_PIN_PAGE_ENABLED=true`, testing only): *Confirm & release* in chat sends a one-time link `/w/pin/<token>` (10 minutes, bound to the number, account and deal; only its hash is stored). The page (`apps/cleer_user/lib/ui/whatsapp/whatsapp_pin_screen.dart`, public, no sign-in) calls `whatsAppPinAction` (API key), handled by whatsapp-assistant (`shared/wa-bot/pin-page.ts`). That passes the PIN to the app's own `releaseFunds`, run as the customer, so the PIN check, its 30-minute lock and every release rule are the app's. Accounts made in chat set their first PIN there (marked `WASIGNUP#<userId>` at sign-up). Any other account without a PIN confirms with its Cleer password, as the app does; a WhatsApp link never gives an existing account its first PIN. 5 refused tries end the link. After release the chat posts *Payment released* with the menu, and the page shows *Back to WhatsApp* (`WHATSAPP_CHAT_NUMBER`).
- **Connect:** send any message ("Hi"), open the one-time link (15 minutes, single use), sign in and tap Connect. A matching phone number alone never connects an account. With sign-up in chat on, the same welcome card says *reply JOIN to sign up right here*; JOIN starts at the first-name question.
- **"Hi" always gets an answer:** the menu (connected), the welcome card (not connected), or, while the chat waits for the team, *A Cleer team member will reply here soon · Reply MENU…* (at most once per `RULES.whatsapp.staffNudgeEverySec`; the chat stays queued). Only a team member who replied within `staffWaitMs` keeps a greeting for themselves.
- **Menu:** My deals, Start a deal, More (Pay for a deal, Confirm delivery, Report a problem, Receipts, Talk to a person, Disconnect). Customers can tap a button or type the option's number.
- **My deals:** each deal shows only the next steps for its status and the customer's side (`shared/wa-bot/deals.ts` `nextActions`).
  - **In chat:** Accept, Decline (asks first), Remind. These run the app's own code (`shared/cancel.ts`, `agreement-reminder.ts`).
  - **Links:** Pay, Confirm & release, Receipt and Track open the deal page with `?action=` or `?tab=`. The app opens the matching sheet. Paying and releasing (PIN or password) happen only in Cleer.
- **Start a deal**, either side, one question at a time, with BACK and CANCEL:
  - **Seller:** the money is paid into one of their saved payout accounts, and the buyer is invited by phone.
  - **Buyer:** names the seller's bank and account number, and the name is checked (`shared/bank-recipient.ts`, shared with the app).
  - The finished answers go to the app's own `createAgreement` (client-write), run as the linked customer. No deal rule is copied into the chat code.
- **AGENT / Report a problem:** the chat goes to staff in the admin WhatsApp queue, and the assistant stays quiet until the customer taps a Cleer option or types MENU.
- **STOP:** disconnects the number. The app also has a WhatsApp row under Profile › Manage notifications.
- **Updates (notifications):** every Activity a connected customer would get as a push also goes to WhatsApp (shared/wa-bot/alert-send.ts):
  - In an open chat that is at the menu (or idle), a deal alert is its step's card with the alert as the caption, and the choices as numbers ("Reply *1* to track delivery or *2* to report a problem."); the numbers are saved as the chat's options, so they do what the buttons did. The cards: new deal → `received`, paid (seller) → `funded`, paid (buyer) → `paid`, out for delivery → `onway`, confirm delivery → `release`, released / paid out → `earned`.
  - A chat in the middle of a question, an alert that is not about a deal, or a card Termii refuses: the button message, as before.
  - Outside the 24-hour chat window: the approved template `WA_TPL_UPDATE`, or, once Meta approves it and `WA_TPL_UPDATE_CARD` is set, `cleer_deal_update_card` with the deal's card as its picture.

## Look and wording (house style, 2026-12-05)
- Every message: a *bold title*, one to three short lines, then the action. Links sit on their own line under a bold label ("*Pay securely:*").
- Buttons and list rows use plain words, like the app ("My deals", "Pay now", "Confirm & release"). Emoji appear only as deal status markers.
- Button messages carry the header "Cleer" (or "Deal ABCD-1234") and the footer "Cleer · Payment held safely until delivery".
- After connecting, the confirmation and the menu are one message, so they can't arrive out of order.
- A greeting uses the customer's first name on Cleer, never their WhatsApp profile name.
- **Branded cards:** the connect, deal-created, pay, release and payment-released messages are one message each: the Cleer picture at the top, the words as its caption (links in captions are tappable). A card is never sent as a separate picture before or after other words, and only on the last message of a reply, because a picture arrives later than text (that is what put the logo after the message). The welcome card is `apps/cleer_user/web/wa/wa-welcome.png`; the deal steps' cards (created, shared, received, pay, paid, funded, onway, release, released, earned) are drawn by `scripts/wa-cards/generate.py` in the "Deal created" design, with the tracker at that step, all served at `<PUBLIC_WEB_BASE>/wa/`. They only go out when `WHATSAPP_MEDIA_BASE` is `<site>/wa`. If Termii clearly refuses a picture, the same words go as plain text; if the picture call only times out (`RULES.whatsapp.mediaTimeoutMs`), nothing is repeated, since the card may still arrive.
- **Deal cards with the deal's amount:** with `WHATSAPP_DEAL_CARDS=true` at backend build and the `WA_CARD_KEY` secret (any random string of 32+ characters), a deal step's card shows that deal's own amount: the message points at `<site>/wa/card/c1-<step>-<amount>-<signature>.png`, which the `wa-card` function draws from `wa/base/<step>.png` (shared/wa-card.ts). The address is signed with `WA_CARD_KEY`, so nobody can get a Cleer card with another amount or step out of it, and it shows the amount only (no name, item or code). It needs the backend deploy (outputs `waCardUrl`), the web deploy (the blank cards) and `scripts/deploy-testing.sh hosting` (the `/wa/card/<*>` rewrite). Without the key the steps use `wa-<step>.png`, the same card with "Deal status" and no amount. If a card can't be drawn, the function sends WhatsApp to that plain card instead. "Deal created" says *We've sent it to the other person* only when Cleer sent the deal (the `created` card); otherwise *Share the deal link with the other person* (`shared`). Deal details stay a button message: Termii's button messages take a text header only, so the alerts that go on a card use numbered replies instead. To change the cards, edit and run `python3 scripts/wa-cards/generate.py` (needs Pillow and numpy), which rewrites the PNGs and `shared/wa-card-glyphs.ts`, then bump `CARD_VERSION`.
- **No fixed addresses:** links use `PUBLIC_WEB_BASE` (any bare https origin). Without one, greetings and menus still answer and only messages with links refuse. Header, footer, card names and per-number limits are in `RULES.whatsapp`.
- "Start a deal" shows "Step N of 7" (seller) or "of 8" (buyer). A bank name that matches one bank exactly is taken without asking again.
- Button titles stay within WhatsApp's 20 characters (list rows 24).
- Connect links are 22 characters (16 random bytes), single use, 15 minutes; only their hash is stored.
- Link buttons (WhatsApp `cta_url`) are not in Termii's docs, so links stay as tappable text. Try them once Termii confirms support.
- The app's Profile › Manage notifications shows a green "Cleer on WhatsApp" card with an **Open WhatsApp** button (wa.me link with "Hi Cleer") until the number is connected. The button needs `WHATSAPP_CHAT_NUMBER` (digits only) on growthAction; without it the plain row shows.

## WhatsApp Business profile (set in Termii / Meta, not in code)
- Profile photo: the Cleer mark on navy, `~/Downloads/Cleer-WhatsApp-profile-photo.png` (640×640, made from the brand logo; generator in the session scratchpad). Customers otherwise see a grey avatar.
- Cards use the brand colours: navy #08137A, light blue #58AAFC, white wordmark.
- About: "Safe payments for buyers and sellers". Website: the Cleer site. Category: Finance.
- The name shown above the chat on a tester's phone is whatever they saved the number as in their contacts; customers see the verified name "Cleer".

## Pieces
| Piece | File |
|---|---|
| Webhook (token in URL, stores message, hands it to the assistant) | `functions/whatsapp-webhook/handler.ts` |
| Assistant Lambda | `functions/whatsapp-assistant/handler.ts` |
| Conversation logic (pure, tested) | `functions/shared/wa-bot/assistant.ts`, `create-flow.ts`, `deals.ts` |
| Links, connect tokens, sessions, duplicate guard (AiAllowance table) | `functions/shared/wa-bot/store.ts` |
| Connect / status / disconnect for the app (growthAction) | `functions/shared/wa-bot/link-actions.ts` |
| Termii senders (text, buttons/list, template) and parsers | `functions/shared/termii-whatsapp.ts` |
| Notifications channel | `shared/notification-preferences.ts`, `notification-dispatch.ts`, `dispatch-activity-notification` |
| App screens | `apps/cleer_user/lib/ui/whatsapp/`, `/w/:token` route, `?action=` on the deal details screen |

## Termii formats (checked on real messages, 2026-12-01)
- **Inbound:** `{ type: 'inbound', channel: 'whatsapp', messageId, from, waId, senderName, receivedAt, messageType, message, ... }`. This differs from Termii's docs, which describe `sender` and `message_id`.
- **A tap arrives as text:**
  - `Type: button_reply | Title: Yes | ID: <id>`
  - `Type: list_reply | Title: X | ID: <id> | Desc: …`
  - `termiiChoice()` reads the id. The inbox shows the title.
- **Outbound:**
  - `POST /api/whatsapp/freeform` with `type: 'interactive'`. Buttons use `interactive_type: 'button'` with `buttons[{id,title}]` (3 max). Lists use `interactive_type: 'list'` with `button_text` and `sections[{title, rows[{id,title,description}]}]` (10 max).
  - Templates: `POST /api/send/template` with `data: {"1": …}`.
- **Delivery reports** (`type: 'outbound'`) arrive at the same webhook and are ignored. Staff replies show "accepted", not "delivered".

## Settings on testing
`WHATSAPP_PROVIDER=termii`, `WHATSAPP_TERMII_BASE_URL=https://v4.api.termii.com`, `WHATSAPP_PHONE_NUMBER_ID=<Termii device id>`, `WHATSAPP_CHAT_NUMBER=2348140779765`, `WHATSAPP_MEDIA_BASE=https://testing.cleerpayments.com/wa`, `WHATSAPP_SIGNUP_ENABLED=true`, `WHATSAPP_PIN_PAGE_ENABLED=true`, `WHATSAPP_BUSINESS_ACCOUNT_ID=termii`, `WHATSAPP_WEBHOOK_ENABLED`, `WHATSAPP_SUPPORT_ENABLED`, `WHATSAPP_SEND_FUNDS_ENABLED`, `WHATSAPP_ASSISTANT_ENABLED`, `WHATSAPP_NOTIFICATIONS_ENABLED`, `WA_TPL_UPDATE=<Termii template id>`; secrets `WHATSAPP_API_KEY` (Termii key) and `WHATSAPP_WEBHOOK_VERIFY_TOKEN` (the `?token=` in Termii's webhook URL). SMS codes for +234 numbers use `TERMII_SMS_*` and `TERMII_API_KEY`, with AWS as fallback.

## The update template (create in Termii, category UTILITY, English)
Name: `cleer_deal_update`

> Hi {{1}} 👋
>
> *{{2}}*
> {{3}}
>
> Reply *MENU* to see your deals on Cleer.

Samples:
- {{1}} = `Ada`
- {{2}} = `Payment received`
- {{3}} = `₦450,000 for deal ABCD-1234 is held safely by Cleer until delivery is confirmed.`

When it is approved, put its Termii template ID in `WA_TPL_UPDATE` and deploy testing.

## The deal invite template (Svc-9, shared/deal-invite.ts)
Submitted 2026-12-10 on the CleerPayments device as `cleer_deal_invite` (Utility, English), template ID `01a26075-9ebd-7b67-8193-e243ad95cc58`:

> Hi, {{1}} sent you a deal on Cleer for {{2}}. Cleer holds your payment safely until you have it.
>
> Open the deal: {{3}}
>
> Reply here if you have any questions.

{{1}} seller, {{2}} item, {{3}} deal link. Once Meta approves it, deploy testing with `WHATSAPP_DEAL_INVITE_TEMPLATE=<that ID>` and `WHATSAPP_VOICE_DEALS_ENABLED=true`. Until then invites go by text (testing sets `OTP_DELIVERY=aws`).

## The seller invite template (not submitted yet; shared/deal-invite.ts inviteSellerToDeal)
A buyer started a deal in chat with a seller who is not on Cleer. Name `cleer_seller_invite`, Utility, English, no buttons:

> Hi, {{1}} wants to pay you {{2}} for {{3}} on Cleer. The money is held safely until the buyer has the item.
>
> See the deal: {{4}}
>
> Reply STOP to opt out.

Samples: {{1}} = `Ada`, {{2}} = `₦25,000`, {{3}} = `Ankara dress`, {{4}} = `https://testing.cleerpayments.com/a/ABCD-1234`. Once approved, deploy with `WHATSAPP_SELLER_INVITE_TEMPLATE=<Termii id>` (it goes into the assistant's `WA_PEERS` parameter, not its settings). Until then the seller gets a text message.

## The daily summary template (not submitted yet; shared/wa-bot/daily-summary.ts)
Until it is approved the 8pm summary goes as `cleer_deal_update` ({{2}} = `Your day on Cleer`). A dedicated one, `cleer_daily_summary`, Utility, English, same three variables:

> Hi {{1}}, here is {{2}}:
>
> {{3}}
>
> Reply MENU to see your deals on Cleer.

Once approved, deploy with `WA_TPL_DAILY=<Termii id>`.

## The shop question template (shared/shop-ask.ts; not submitted yet, owner to approve the wording)
Cleer asks a shop found on Google, for a buyer, whether it has an item. Name: `cleer_shop_ask`, English, no buttons, no link.

> Hello {{1}}. A customer near {{2}} is looking for: {{3}}
>
> Do you have it? Reply YES or NO.
>
> This is Cleer, a payment service in Nigeria that helps buyers find shops. Reply STOP and we won't message you again.

Samples: {{1}} = `Kemi Phones`, {{2}} = `Ikeja`, {{3}} = `iPhone 13 Pro 128GB`.

- The shop has not asked to hear from Cleer, so Meta is likely to class this as **Marketing**, not Utility, and may ask how the number was obtained (a public Google Maps business listing).
- Nothing is sent until the template's Termii id is saved for the environment: `scripts/shop-ask-switch.py on <id>` (testing only; `off` and `status` too). No deploy is needed.
- Limits are in `RULES.shopAsk`: 10 questions a buyer a day, 3 a shop a day from everyone, 300 in all; a shop with a question unanswered is not sent another; STOP is kept for good (`scripts/shop-ask-switch.py unstop <number>` undoes one).
- The shop's reply reaches the buyer under "Your requests". A plain YES or NO is read without AI; anything else by the small model (search share of the AI money), and if still unclear the shop is asked once more, then its words are passed on.

## The card templates (to submit once approved by James; not submitted yet)
Both are Utility, English, with an IMAGE header. Termii sends them with `POST /api/send/template/media` and `media: {url, caption}` (from Termii's template docs; confirm the path with Termii when submitting). The picture is the deal's own card, so it shows that deal's amount.

`cleer_deal_invite_card` (`WHATSAPP_DEAL_INVITE_CARD_TEMPLATE`): header sample `wa/wa-received.png` (the "You have a new deal" card), body the same as `cleer_deal_invite`, no buttons. With it set, an invite whose card can be drawn goes as this template; otherwise as `cleer_deal_invite`.

`cleer_deal_update_card` (`WA_TPL_UPDATE_CARD`): header sample `wa/wa-funded.png` (the "The buyer has paid" card), body the same as `cleer_deal_update`, no buttons. Used for deal alerts outside the chat window; other updates keep `cleer_deal_update`.

On Meta directly (`WHATSAPP_PROVIDER=meta`) the invite sends the card as the template's image header component.

## Test script (testing, sandbox payments)
1. Send "hi" → open the link → sign in → Connect → "✅ Connected" and the menu.
2. My deals → pick a deal → the buttons fit its status.
3. Start a deal → I'm selling → answer each question → Create deal. The buyer's phone gets the invite; the deal shows in the app.
4. On the buyer's WhatsApp: My deals → Pay now → the link opens the payment sheet → sandbox payment. Once the template is live, both get "Payment received".
5. Start a deal → I'm buying → bank and account → name check → Create. The seller must accept in Cleer within 48 hours.
6. Report a problem or AGENT → the thread is in the admin WhatsApp queue → a staff reply arrives on the phone.
7. Confirm & release link → PIN → released. Receipt link.
8. STOP → disconnected; no more updates.
