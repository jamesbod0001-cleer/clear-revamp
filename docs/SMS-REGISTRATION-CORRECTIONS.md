# US SMS registration corrections

Status: **version 5 is REVIEWING** (submitted 30 November 2026). Version 4 was denied on 14 November 2026 for business verification; see the last section. Submission and review are not approval. US SMS remains disabled.

## Rejection and corrections

Version 3 was denied for **Inaccessible SMS Terms and Conditions**. Version 2 reported unclear opt-in language; version 1 reported an incomplete use-case summary. The old policy fields pointed to the homepage, and the opt-in description incorrectly described texting JOIN after seeing signage.

The corrected submission identifies **Cleer Limited**, a Nigerian private limited company, using the owner-supplied Nigerian address and postcode **101241**. The owner-confirmed TIN is stored in AWS with identification type OTHER and issuing country NG; it is not reproduced in repository files. These details have not been independently verified against government records.

Monthly volume is the owner's confirmed **10,000**. Customer support remains **admin@cleerpayments.com**, and the contact phone uses international format. The OTP-only program description and verification/password-reset samples match the implemented AWS sender.

## Published policies and consent

- [Public SMS verification terms](https://testing.cleerpayments.com/sms/terms.html)
- [Public privacy notice](https://testing.cleerpayments.com/sms/privacy.html)

Both documents identify Cleer Limited as the Nigerian operator. They explain purpose, request-based frequency, message/data rates, STOP/HELP, support, delivery limitations and the use of mobile information. Mobile opt-in data and consent are excluded from marketing sharing. Both pages return public HTTP 200 without signing in, exactly match source, and render at 390px and 1200px without horizontal overflow.

Signup, recovery and resend actions now display a separate SMS consent dialog. The checkbox starts unchecked; Send code is disabled until selected. Not now requests no message. Links point directly to the published pages. The consent version and timestamp travel in request-scoped Cognito metadata; they do not persist as a global grant for another request. For AWS +1 sends, the sender requires a fresh declaration and records its version, source, time, trigger and hashed destination reference. The audit excludes the raw phone number, arbitrary request metadata and OTP. This declaration is evidence of the client action, not independent identity proof. Real Cognito metadata propagation and SMS delivery still require controlled post-approval acceptance testing.

The registration now uses **DIGITAL_FORM**, not TEXT. Its replacement attachment is the [implemented Flutter consent dialog](sms-registration/opt-in-consent.png), rendered in the test harness with no real customer data. The submission explicitly describes the evidence as a test rendering, not proof of live US delivery. Attachment size is 192,957 bytes, below AWS's 400 KB limit.

The pending US sender's default HELP reply was replaced with Cleer support, frequency/rates and opt-out information; STOP retains AWS-managed OPT_OUT behavior with a branded confirmation. Configuration was read back and verified. Actual handset replies have not been tested while the sender is pending.

## Access limitation disclosed to reviewers

Phone-based registration still requires phone ownership verification. Existing accounts can sign in with verified email/password, and support can assist with access questions. At the time of submission, automatic email-only registration had not been added or claimed. A later, separate email-verification flow is documented below. Declining SMS does not send a code. This limitation is stated in the UI, terms and registration description rather than disguising an email code as phone verification. AWS/carriers may request further changes to this access flow; submission does not certify compliance or guarantee approval.

## Validation and testing deployment

- Backend type checks and **183 tests** passed (98 shared, 85 handler), including freshness/version validation and audit data minimization.
- **98 customer tests** passed, including decline/no-send, unchecked default, scoped metadata and mobile layout. Customer analysis reported no errors; existing unrelated warnings/style findings remain.
- Customer and admin release web builds passed. Backend reached UPDATE_COMPLETE.
- Testing customer hosting job **32** and testing-admin job **10** succeeded; published JavaScript hashes match the release artifacts.
- Public app configuration still reports SMS-only delivery, WhatsApp unavailable and `nanpSmsReady=false`. Payment initiation remains disabled.
- Main/feature hosting, Flutterwave credentials and dashboard settings were untouched. Feature hosting job remains 104. The US origination number's HELP/STOP configuration was updated specifically for this registration.

## Submission evidence and remaining activation

AWS returned `VersionNumber=4`, `RegistrationVersionStatus=SUBMITTED`, and submission time `2026-11-13T00:18:17-06:00`. Registration ID: `registration-a6ffb1b9ec504e1a882edac979cc0e25`. A subsequent read confirmed `RegistrationVersionStatus=REVIEWING` with review start `2026-11-13T00:18:21.474-06:00`.

Wait for AWS/carrier review and address any further feedback. After approval and sender activation, run a controlled end-to-end test covering explicit consent, metadata propagation, actual code delivery, confirmation, resend, STOP and HELP. Update any prelaunch availability wording, then enable US SMS only after acceptance checks succeed. Do not remove `NANP_SMS_READY=false` merely because the form was submitted.

No OTP, real payment or customer-account creation was performed during this work. No approval date or review duration has been assumed.

## Sources

- [AWS toll-free registration form and required fields](https://docs.aws.amazon.com/sms-voice/latest/userguide/registrations-tfn-register.html)
- [AWS rejection reasons and remediation](https://docs.aws.amazon.com/sms-voice/latest/userguide/registrations-tfn-rejection-reason.html)
- [AWS permission and opt-in guidance](https://docs.aws.amazon.com/sms-voice/latest/userguide/best-practices.html#best-practices-sms-obtain-permission)
- [Cognito custom SMS sender metadata](https://docs.aws.amazon.com/cognito/latest/developerguide/user-pool-lambda-custom-sms-sender.html)

## Signup page follow-up · 13 November 2026

Testing customer hosting job **33** deployed a more compact international signup page. SMS terms/privacy are small footer links below the primary action and Nigerian-number alternative. A single country-code dropdown sits beside the phone field; redundant country selection and SMS explanation were removed. The page explains unavailable phone verification near the top and offers sign-in/support actions. While delivery is held, the primary action checks availability instead of displaying a disabled Continue button. Refresh preserves entered details; supported destinations still proceed through explicit consent before requesting a code. The consent dialog used in the submitted evidence is unchanged.

All **100 customer tests** pass; the customer release build passes, and targeted analysis reports no errors or warnings (four informational style findings remain). The deployed JavaScript matches the release artifact. Admin remains on job 10, feature hosting remains on job 104, and the backend and payment settings were not redeployed or changed for this UI follow-up. AWS registration version 4 was read back as **REVIEWING**. US/Canada signup remains held until approval, sender activation and controlled acceptance testing. This is an external delivery blocker, not a promise that the redesign enables US signup.

## Email signup follow-up · 13 November 2026

Testing customer job **34** restores Email as the default international signup channel. It uses native Cognito email verification, separately from phone verification. US/Canada SMS availability no longer blocks email signup. Email-registered users log in with email until their phone ownership is separately verified. WhatsApp is visible but unavailable because testing has no delivery provider connected. SMS terms/privacy remain footer links; SMS consent applies only to SMS requests.

The testing backend deployment completed successfully. **199 backend tests** (112 shared, 87 handler) and **104 customer tests** passed. Runtime checks confirmed access-token contact lookup, rejection of unverified profiles, an email-verified/phone-unverified profile, and KMS decryption. Isolated suppressed test identities and the test profile were deleted. No real verification message was sent; actual inbox/code completion still needs a controlled user check. Main hosting and payment holds were preserved.

See [Email signup implementation](EMAIL-SIGNUP.md) for proof separation, limits and remaining delivery checks. The registration submission and its original screenshot above remain historical evidence; email availability does not activate US SMS.

## WhatsApp inbox preparation · 13 November 2026

The direct-Meta staff inbox and disabled inbound webhook are deployed to testing; testing-admin is now hosting job **11**. WhatsApp delivery remains disabled until secure Meta configuration and number migration/acceptance are completed. The existing WhatsApp Business mobile account was preserved. Email signup stays enabled and US SMS remains held. This work does not change the submitted SMS registration or establish a new carrier approval status. See [direct-Meta implementation and cutover notes](WHATSAPP-DIRECT-META.md).

## Version 5 · 30 November 2026

Version 4 was denied on 14 November 2026: **Business Verification Failed** (the company details could not be verified against business registries). AWS's remedy is to resubmit with an official registration document showing the legal name and number used on the form.

Version 5 changes, all other answers copied unchanged from version 4:

- The CAC certificate of incorporation for CLEER LIMITED is attached in `companyInfo.businessRegistrationDoc`.
- The company identification number is now the CAC registration (RC) number shown on that certificate, type OTHER, country NG, instead of the tax identification number. The owner chose this.
- The opt-in description now says a text message is not required because sign-up by email verification is available.

AWS returned `VersionNumber=5`, `SUBMITTED` at `2026-11-30T19:54:46-06:00`; a read a few seconds later showed the registration `REVIEWING`. `NANP_SMS_READY` stays `false` until approval, sender activation and a controlled delivery test.

Not done: https://cleerpayments.com (the website on the form) does not show the legal company name, address or a contact email. Reviewers compare the website with the company details, so adding them there would help; that is the production site and was left untouched.
