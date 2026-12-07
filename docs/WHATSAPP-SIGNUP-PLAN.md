# Plan: create a Cleer account inside WhatsApp (testing only)

Status: sign-up built locally 2026-12-06 (not deployed). Changed from this plan: the phone is proved by a Cognito code texted to the number (not taken from WhatsApp alone), and the profile is made by calling syncProfile with the new account's token and a real identity id, so no placeholder identityId and no client-write or User model change. Email is stored unverified for now.

## Goal
Someone who has never used Cleer sends "hi" to the Cleer WhatsApp number and, in about a minute, has an account and can start or accept a deal without opening a web page. Their password and PIN are never typed into the chat. They set them once, on a Cleer page, at their first money step (pay or release).

## The customer's view

**New number sends "hi":**
> *Welcome to Cleer*
> Buy and sell safely: Cleer holds the payment until delivery is confirmed.
> [Create my account] [I already have one] [What is Cleer?]

- **I already have one:** today's connect link, unchanged.
- **Create my account** (each step has BACK and CANCEL):
  1. "What's your first name?"
  2. "And your last name? Use the name on your bank account or ID." The bank name check relies on this.
  3. "Your email address? We'll send receipts there." [Skip]. If they give one, Cleer emails a 6-digit code and they type it back. Email is optional, as in the app today.
  4. Review and terms: "Ada Obi · +234 803 … · ada@… By creating an account you agree to Cleer's Terms and Privacy Policy (link)." [Create account] [Change]
  5. "*Your Cleer account is ready*" plus the usual menu (My deals, Start a deal, More). The number is connected automatically.

**First money step.** When they tap Pay now, Confirm & release, or set up a payout account, the link opens a **Finish setting up** page instead of the usual sign-in:
- Their phone number is already filled in. Cleer sends a code to their WhatsApp (SMS if WhatsApp fails).
- They create a password, then a 6-digit PIN.
- Then the page continues straight to the payment or release they asked for.

They do this once. After that the money links open as they do today.

**What a chat-only account can't do until the password and PIN are set:** pay, release, receive a payout, log in to the app, or change contact details. Starting, accepting and declining deals, reminders, tracking and talking to staff all work.

## Why this is safe enough
- **The phone is proven by WhatsApp itself.** Messages come from that number through Meta, so it is as strong as an SMS code for the start. The money step still sends a fresh code to that number before a password exists.
- **No secrets in chat history.** The password and PIN are only ever typed on the Cleer page.
- **No money moves without a PIN**, exactly as today.
- **Same rules as app sign-up:** one account per phone and per email (`claimNewProfileContacts`), and closed-account numbers get no new sign-up offer (`returningContact`).
- **Rate limits:** at most 3 sign-ups started per number per day. All chat sign-ups are counted in admin, so abuse is visible.
- **Recycled SIMs:** if the number is already on a Cleer account, the chat never creates a second one. It offers "I already have one" (the connect link, which needs that account's password).

## How it works (backend)

| Piece | Change |
|---|---|
| `wa-bot/signup-flow.ts` (new) | Name → last name → email (+ code) → review → create; reuses the create-flow step and BACK/CANCEL machinery |
| `wa-bot/assistant.ts` | Unlinked numbers get the three-button welcome instead of the connect card; sign-up gated by `WHATSAPP_SIGNUP_ENABLED` (off = today's behaviour) |
| `shared/wa-signup.ts` (new) | Server-side account creation: Cognito `AdminCreateUser` (phone verified = true, names, email unverified or verified after the code, invites suppressed) → random unusable password → User row built the same way `syncProfile` does, with `signupChannel: 'WHATSAPP'` and `setupPending: true` → WhatsApp link written (`WALINK`) |
| `identityId` | The User row needs a storage identity id, which only the app can supply at sign-in. Chat accounts get a placeholder (`pending:<sub>`); `syncProfile` replaces it on first app or web sign-in. Anything that stores files (selfie, evidence) already happens after sign-in. |
| `data/models/user.ts` | Add `signupChannel` and `setupPending` (server-owned) |
| `client-write` `syncProfile` | On first sign-in, fill the real `identityId` and clear `setupPending` once a PIN exists (shared with session 1a: coordinate) |
| Money actions (`releaseFunds`, payment start, payout setup) | No change: they already require a PIN or password, which a chat-only account doesn't have |
| Finish-setup page (app, `/w/finish/:token`) | One-time link token (same store as connect links, 30 min). It sends a code through Cognito forgot-password (the custom SMS sender already supports WhatsApp delivery via `custom:otp_channel`), then the password, then signs in, then sets the PIN (existing `setPin`), then goes to `?action=pay`/`release` |
| Email code | Small sender using the existing email provider; 6 digits, 10 minutes, 5 tries, hashed in the AiAllowance table like connect tokens |
| Permissions | whatsappAssistant gets `cognito-idp:AdminCreateUser`, `AdminSetUserPassword`, `AdminUpdateUserAttributes`, `AdminGetUser` on the user pool only |
| Admin | Users list shows "Joined on WhatsApp" and whether setup is finished |

## Settings (testing only)
- `WHATSAPP_SIGNUP_ENABLED=true` on whatsappAssistant (empty everywhere else).
- `USER_POOL_ID` passed to whatsappAssistant.

## Tests
- Sign-up flow: each step, BACK, CANCEL, timeout, skip email, wrong email code ×5.
- Number already on an account: no new account, connect offered.
- Email already on another account: refused with the same words as the app.
- Rate limit.
- A chat-only account can create, accept and decline deals, but pay, release and payout setup refuse with "Finish setting up".
- Finish-setup token: single use, expiry, wrong account.
- `syncProfile` fills `identityId` and keeps the profile.
- Tap-through on a phone that has never used Cleer: hi → create → start a deal → pay link → finish setup → sandbox payment → release.

## Open questions for the owner
1. **Last name and the bank name check:** ask for it in chat (planned), or take only a first name and ask for the legal name at the money step?
2. **Email:** optional (planned) or required?
3. **ID check (KYC):** keep the current limits (a chat-only account sits at the lowest tier until ID is checked in the app), or ask for BVN/NIN in chat? Planned: no ID numbers in chat.
4. **WhatsApp Flows** (Meta's in-chat forms): ask Termii if they support them. If yes, the password and PIN could later move into a masked in-chat form, so even the money step needs no web page.

## Order of work
1. Backend sign-up (flag off), tests.
2. Finish-setup page and `syncProfile` change (coordinate with session 1a, which is editing client-write).
3. Deploy to testing with the flag on and settings captured. Tap-through on a fresh number.
4. Admin label.
