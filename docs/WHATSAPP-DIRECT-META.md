# Direct Meta WhatsApp setup

## Current state · 13 November 2026

The testing backend deployment completed, and testing-admin hosting **job 11** succeeded. The hosted JavaScript hash matches the release build. Customer testing hosting and main/feature hosting were unchanged.

The WhatsApp webhook is deployed but **disabled**, as are support sending and WhatsApp OTP delivery. Email signup remains enabled; US SMS and payment initiation remain held. No Meta account, partner connection, number registration or mobile-app account was modified by this deployment.

The chosen business number is currently active in the WhatsApp Business mobile app. Meta rejected its standard API verification as already in use. Its last-seen new Phone Number ID is `1412846335252816`; that does not prove verification or Cloud API registration has completed. The owner wants Cleer admin as the main inbox and access through the admin website on a phone. Mobile-app coexistence is not part of the selected implementation.

## Implemented inbox

- Separate **In-app** and **WhatsApp** queues in the existing permission-checked staff support console.
- Phone layout with drawer navigation, a compact queue selector and a conversation context sheet; desktop retains its navigation rail and context panel.
- Text replies and status labels for pending, accepted, sent, delivered, read, failed and unconfirmed messages. Meta acceptance is not labelled as delivery.
- A separate Resolve action changes queue state without sending a WhatsApp message.
- Existing committed-change subscriptions update open inboxes and conversations, with the existing refresh fallback. External WhatsApp changes are staff-only.
- External contacts are not linked to Cleer financial accounts by phone or display name. Their threads have no customer participants, financial profile links or automated Ava replies. Staff are directed to authenticated in-app support for account-specific information.
- Incoming text, button replies and BSUID-only contacts are supported. Other message types appear as explicit unsupported-attachment notices. Media download/upload and mobile-app chat-history import are not implemented.

## Backend controls

The endpoint implements Meta's GET challenge check and constant-time HMAC-SHA256 validation over the raw POST body. Both selected account and sending-number IDs must match before any event is stored. Bodies are limited to Meta's documented 3 MB maximum. Batches use bounded concurrency; persistence failures return 503 for Meta retry. Payloads, contact details, codes and secrets are not logged.

Messages use deterministic IDs, and DynamoDB transactions commit deduplication and thread state together. Revision conditions protect concurrent writes. Replayed messages cannot reopen a resolved conversation; older messages cannot extend the 24-hour service window. A new customer message can reopen a resolved conversation.

Outbound replies require active staff permissions/MFA and use the recipient saved on the thread, not a client-provided destination. The server checks account/sender identity and the last customer message, allowing a 30-second margin before the 24-hour boundary. Closed-window support replies are blocked; an OTP template is never substituted for support.

A client-generated request ID claims a durable outbound attempt before any provider call. Reusing it with a different actor or text is rejected. The same request is never sent twice, including after a timeout or persistence failure. Unconfirmed attempts require operator review; refreshing the browser and composing a new request is not an automatic recovery mechanism. Signed delivery receipts are matched to the recorded request, destination and sender; out-of-order receipts cannot regress delivered/read status. A reply sent concurrently with a new customer message does not resolve that newly changed conversation.

Direct Graph API endpoints are allowlisted, bearer-token redirects are forbidden and requests time out after eight seconds. The OTP sender preserves the configured template language and requires a Meta message ID before claiming acceptance.

## Secure account setup before migration

1. Obtain the **WhatsApp Business Account ID**, **Meta App ID**, the selected **Phone Number ID**, a sufficiently long-lived **system-user access token**, and the matching **Meta App secret**. IDs are not secrets; tokens and App secrets must never be pasted into chat or committed. The business portfolio ID is not the WABA ID.
2. Use the matching app/account owned by Cleer Limited. Confirm its company details, billing eligibility and publication requirements. The screenshots previously showed an unpublished app and a billing warning; this deployment does not establish that either is resolved.
3. Stage the webhook while the number is still active on the phone:

   ```sh
   cd /Users/jamesbod/cleer-revamp/cleer-app
   python3 scripts/set-testing-whatsapp.py --webhook-only
   ```

   AWS access must be active in that terminal. The tool accepts the access token and App secret at hidden prompts, validates the app/token pairing and WhatsApp permissions using Meta's read-only APIs, and checks the selected number belongs to the WABA. It does not migrate or verify the number, send a message, or deploy anything. Short-lived temporary tokens are rejected. Add `--check-only` to validate without saving.

4. The tool saves testing-only SecureStrings and branch settings. It stages `WHATSAPP_WEBHOOK_ENABLED=true` but leaves both sending flags false. Existing email/payment/SMS settings are preserved. Temporary secret files use 0600 permissions and are removed even if saving fails. An existing webhook verification token is preserved. Partial saves can be rerun but are not automatically rolled back.
5. Deploy the staged **testing** backend settings. Retrieve the verification token privately using the command printed by the setup tool. Configure the actual callback URL from Amplify outputs in Meta, verify the challenge, subscribe to `messages`, and validate signed test requests before any migration. The currently disabled endpoint returns 503 and cannot yet pass Meta's challenge.
6. Verify `cleer_otp` is an approved AUTHENTICATION template with its exact locale. Re-run the setup tool without `--webhook-only` after number verification/template approval to validate full readiness. This still does not enable sending.

The tools do not subscribe the app to a WABA automatically, approve templates, fix billing, publish the Meta app or certify migration eligibility. Those remain explicit setup checks.

## Cutover and acceptance

Do **not** delete or disconnect the current WhatsApp Business mobile account merely because the testing inbox is published. First confirm ownership/access, preserve needed conversation records, validate the webhook and inbox, and prepare the direct-Meta registration steps. Discuss downtime and the effect on mobile-app history/access with the owner before the final migration action. Phone access in the selected design means signing in to Cleer admin through its website; it is not continued use of the WhatsApp Business app.

Once migration/registration and billing are complete, enable support/OTP only for controlled acceptance checks on testing. Verify actual OTP receipt, confirmation, resend, invalid/expired codes, an inbound customer enquiry, an admin reply, delivery receipts and mobile-browser operation. Keep email signup and payment/US SMS holds intact. Do not reuse the payment webhook or remove Termii/360Dialog connections as an unrelated cleanup step.

## Validation

- **217 backend tests** passed (126 shared, 91 handler), plus backend type checks.
- **25 admin tests** passed across the full admin suite and added mobile-shell tests; targeted analysis reported no issues. Release web build passed, with an existing Cupertino font warning.
- **6 offline setup-tool tests** passed: testing-only writes, sending holds, read-only mode, unverified/short-lived credentials, preservation of unrelated settings and secret-file cleanup.
- The deployed webhook returned 503 while disabled; deployed sender/support/payment/SMS holds were read back and verified.
- Real testing DynamoDB integration checks exercised atomic writes, concurrent inbound messages, duplicate suppression, idempotent replies, delivery ordering and resolved-thread replay. All isolated fixture records were removed. The provider was stubbed: **no real Meta request or customer message was sent**.
- Handset delivery, Meta webhook handshake and real staff browser sign-in were not exercised in this rollout. They remain acceptance requirements.

## Official references

- [Meta WhatsApp Business Platform](https://developers.facebook.com/documentation/business-messaging/whatsapp/overview)
- [Webhook verification and signatures](https://developers.facebook.com/documentation/business-messaging/whatsapp/webhooks/create-webhook-endpoint)
- [Webhook retries and payloads](https://developers.facebook.com/documentation/business-messaging/whatsapp/webhooks/overview)
- [Service messages and the 24-hour window](https://developers.facebook.com/documentation/business-messaging/whatsapp/messages/send-messages)
- [Copy code authentication templates](https://developers.facebook.com/documentation/business-messaging/whatsapp/templates/authentication-templates/copy-code-button-authentication-templates)


## Deployed OTP readiness check — 13 November 2026

Read-only AWS inspection confirmed SMS production access (SNS is not in the sandbox), transactional SMS, and a USD 50 monthly spending limit. The US toll-free number is PENDING and registration version 4 remains REVIEWING. NANP_SMS_READY remains false; US/Canada signup must not be advertised as SMS-ready. Other destinations remain eligible in the existing router, but eligibility is not proof of handset delivery or destination-specific approval.

WhatsApp OTP remains disabled. The deployed sender has no Meta messages URL, the webhook has no business-account ID, and the stored messaging credential is not a Meta access token. App-secret and webhook-verification-token configuration is also absent. The dedicated phone-number ID is configured, but this does not establish completed number registration. No messages were sent and no provider flags were changed.

Six focused OTP-routing and Meta-adapter tests passed. Complete secure direct-Meta setup using scripts/set-testing-whatsapp.py, then validate approved authentication template, number registration, webhook subscription, billing and a controlled real delivery before enabling WhatsApp. Keep email signup available independently. Offer SMS and WhatsApp as explicit available choices; an email code proves email ownership, not phone ownership.
