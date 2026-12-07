# Gap implementation and validation notes

Updated 1 November 2026. Changes remain in the working tree; nothing was deployed.

## Codebase summary

This is a Flutter workspace with customer and administrator apps, shared domain/API/UI packages, and an AWS Amplify backend. AppSync exposes server actions for identity, agreements, delivery, disputes and growth features. DynamoDB records and streams drive notifications and financial processing. Cognito handles authentication; Flutterwave adapters handle funding/payout/refund verification; provider adapters isolate identity and messaging services. The supplied HTML is a prototype reference, not the deployed application.

## Local verification

| Check | Result |
| --- | --- |
| Backend shared tests | 52 passed |
| Backend handler tests | 54 passed |
| User Flutter tests | 53 passed, including device inventory/error/forget, unavailable notification channels and GPS/map guards |
| Core Flutter tests | 12 passed |
| Admin Flutter tests | 13 passed: security UI, authenticator enrollment gates, and actual AWSJSON response decoding |
| Reference and CI script tests | 19 passed |
| Backend TypeScript check | Passed; only generated `$amplify/env/*` imports exempted |
| User/admin static analysis | Zero errors; warnings and informational issues remain |
| Infrastructure | CDK synthesis passed using dummy credentials, without deployment |
| Web releases | Both applications compile with `flutter build web --release` |
| Whitespace | `git diff --check` passed |

These checks use controlled test data and provider fakes. They do not establish real identity-provider compatibility, successful bank settlement, delivery of messages or operation on physical devices. The tests cover selected security boundaries; they are not acceptance tests for every prototype state.

The test suite checks exclusive identity claims, age boundaries, missing liveness, administrative permissions/redaction, release bypass attempts, fresh-auth helper behavior, canonical fee-recovery binding, notification opt-outs/concurrent edits/ambiguous sends, rider link scoping/GPS throttling/delivery code order, analytics boundaries, and read-only Copilot fallback/source handling.

## Configuration and rollout details

- **Identity:** the user has not selected a provider. Configure the existing `IDENTITY_PROVIDER` adapter and its secrets/endpoint settings after contract testing. `mock` cannot run in `prod`. Dojah field mappings follow its documented NIN/BVN formats, but absent liveness or full BVN-linked NIN cannot be replaced by inferred confidence. Failed verification stays blocked. Rotate `NIN_PEPPER` only with a controlled claim migration and `NIN_PEPPER_PREVIOUS` checks; simultaneous old/new deployments do not provide a cross-pepper distributed lock. Legacy verified users need an explicit migration/reverification plan.
- **Cognito:** backend client enables password authentication for server reauthentication. Deploy it together with the release action/client update. TOTP remains required for staff, and staff elevation requires an actual fresh TOTP challenge. Remembered-device tracking is enabled on explicit user request. Forgetting a device and global signout have different effects; existing access-token validity still follows Cognito policy.
- **Maps:** `MAP_TILE_URL` and `MAP_ATTRIBUTION` are Flutter build-time defines. The testing web build (`deploy-testing.sh web`) uses Stadia Maps tiles with no key: Stadia allows the site by domain, and only `testing.cleerpayments.com` is on the allowed list, so the live web address must be added in the Stadia account before go-live, along with a paid plan (the free plan covers development and testing only). The Stadia key is for mobile and server use and must never go into a web build; mobile builds still fall back to OpenStreetMap until that key is wired in from a secret store. With no defines, tiles are OpenStreetMap. Tiles load only after opening the map, with linked attribution and app user agent. Coordinates shown are received proof locations, not certified continuous rider tracking or a navigation route.
- **Riders:** newly assigned riders receive expiring fragment-token links through the configured messaging adapter. Only the hash is stored. Tokens expire after 48 hours and stop working after reassignment/terminal state. Existing assignments do not automatically gain a link. Validate real mobile GPS permissions, SMS, code delivery and invalid/expired links on staging.
- **Notifications:** push uses the configured Pinpoint application; email requires `NOTIFICATION_FROM_EMAIL` and a verified sender/SES setup; SMS requires a configured non-mock messaging provider. Channel availability is enforced on the server. A version integer protects preference edits; AWSJSON itself is not compared as a scalar conditional value. Delivery claims are persisted before provider sends; pending records after timeout require reconciliation rather than blind resend. They are not delivery receipts.
- **Admin safeguards:** policy defaults leave office-only access and fresh money reauthentication off; linked-account blocking and off-shift alerts are on. Policy changes need independent approval. Configure actual office/VPN ranges, test approved and denied networks, and retain operational recovery access before rollout. Time-limited grants require an independent active reviewer who still permanently holds the permission. Explicit denials override grants. Registered installation hashes are a best-effort link signal, not reliable hardware attestation.
- **Copilot:** the Bedrock model/region can be configured through `ADMIN_COPILOT_MODEL_ID`/`SUPPORT_LLM_REGION`. Validate regional availability, access and latency. Unavailable models yield a labelled rules summary; suggestions require a human decision and cannot execute financial actions.
- **Money migration:** deploy optional recovery ownership fields with the updated payout worker. Preserve stable payout keys and reconcile existing failed/pending debt reservations before backfill. Never replay an ambiguous provider transfer or refund. Coordinate app upgrades because direct client release transitions are now rejected. The existing two-hour release delay remains.
- **Outstanding payment method:** OPay remains hidden pending actual payment/refund certification; dormant method code is not a validated integration. Hosted card authentication and the wallet waitlist remain intentional.

See [prototype audit](PROTOTYPE-AUDIT.md), [163-step checklist](PROTOTYPE-CHECKLIST.md) and [release runbook](RELEASE-RUNBOOK.md).

## Staff onboarding follow-up

The admin console now exposes staff sign-in only and guides authenticated staff through time-based authenticator enrollment before opening tools. Verified staff email remains the login alias; optional customer phone verification can be skipped without moving an existing customer phone alias. Server staff-role and TOTP checks remain enforced. Bootstrap staff provisioning must be explicitly authorized and audited; do not delete customer identities or force-transfer their phone aliases to resolve a duplicate-signup error.

## Admin API response decoding

The deployed AppSync AWSJSON boundary can return a serialized Lambda JSON string inside another JSON string. The admin client now decodes a bounded number of layers before constructing staff records or list views. The real response shape was checked against the testing API; regression cases exercise unencoded, single-encoded and double-encoded responses, action data, malformed data and GraphQL authorization errors. This fixes the browser Map-construction failure during staff profile loading.

Authenticator enrollment now renders the SDK-generated `otpauth://` setup URI as an on-device QR code labelled with the staff email. Scanning is the primary path; the manual key stays collapsed as a fallback. Confirmation still requires a valid six-digit authenticator code, and enrollment state is cleared after success.
