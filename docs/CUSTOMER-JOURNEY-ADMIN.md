# Customer registrations and journey support

Implemented on 13 November 2026. Testing backend deployment completed successfully; main is outside this change.

## Customers

The admin Customers directory joins native Cognito registrations with customer profiles, including unconfirmed accounts and verified accounts without a profile. StaffMember records and members of the Cognito ADMIN group are excluded. Search accepts name, email, phone or customer ID; contact values stay masked in results. Filters, counts and cursor pagination follow the current directory snapshot.

Registration stages are contact pending, profile pending, profile created, password action required, restricted and account record needs review. Profile created is deliberately not labelled onboarding complete. Native email and phone proof are independent; missing native records produce unknown proof, not a verified claim. Cognito's modification date is not a last-login date.

A customer journey shows registration/profile dates, separate contact verification, identity tier and review statuses, buyer/seller agreements, payments, deliveries, disputes, payouts, refunds, referral reward statuses, in-app support and recorded agreement transitions. Each operational record links to the existing tool where the staff member has permission. Financial decisions and identity approvals retain their existing controls.

Authorized support staff can create an assigned in-app support case for an existing customer profile. Creation is idempotent for the same request ID, audited through adminAction, and sends no message automatically. Staff and missing profiles are rejected. Staff reply through the existing support inbox. A customer who has not completed profile setup cannot yet receive an in-app support case.

## Access and refresh

`customers.read` gates both views on the server and navigation; all existing staff roles initially receive it. Explicit permission overrides revoke it. Support-case creation also requires `support.reply` and existing staff security/MFA. Full contact reveal requires `pii.reveal`, an explanatory reason and a successful audit entry. Journey projections exclude identity documents/identifiers, bank account data, native usernames and provider secrets even when contact details are revealed.

The views use existing live invalidation plus the ten-second foreground refresh fallback. Cognito-only changes rely on polling rather than a Cognito subscription. Large installations should move directory summaries/search into a dedicated indexed read model; this implementation paginates all native/profile records to build an accurate snapshot and uses bounded agreement filters for related records. Read errors are surfaced rather than represented as zero registrations.

## Boundaries

This is a current account directory, not a retroactive analytics system. Anonymous visits, every failed signup/OTP attempt, abandoned forms without a native registration, deleted/expired accounts and historical contact verification timestamps are unavailable. Registration/current profile counts can differ from Overview's profile-only metric. WhatsApp contacts/history are not automatically matched by unverified phone or imported from the mobile app. WhatsApp OTP and inbox activation remain dependent on the separate Meta setup.

No automatic resend, identity override, password disclosure, transaction release, refund, payout or account-unfreeze bypass was introduced. Payment and SMS/WhatsApp environment readiness switches are unchanged.

## Local validation

Backend type check and 227 backend tests passed (127 shared, 100 handler/integration tests). The five customer journey tests passed again after the final legal-name projection correction. All 30 admin tests passed, including mobile directory search and separate contact proof. Targeted Flutter analysis reported no issues and the testing web release build succeeded. The existing Cupertino font warning remains. Renewed AWS access was used to deploy the testing backend. Read-only checks using the existing active staff identity and its actual Cognito groups returned 11 customer registrations: 3 profiles and 8 contact-pending registrations. All 11 customer journey queries succeeded and the native email/phone proof fields remained separate. The staff identity was excluded from the directory, and the actual staff session includes customers.read. Existing payment and messaging holds were verified; email signup remains enabled. No real payment, outbound message or customer support case was created during verification.

Testing admin hosting job 13 succeeded. The served main.dart.js SHA-256 matches the release build, and its backend output asset matches the freshly generated testing output. Customer/main/feature hosting job IDs remained unchanged. Refresh the testing admin and open Customers.
