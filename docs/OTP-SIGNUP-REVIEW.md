# International signup OTP review

Testing verification completed on 12 November 2026. The user confirmed the reported OTP problem occurred while creating an account with a US phone number.

## Findings and repairs

The custom SMS sender could route a phone-verification code to email. Testing now uses SMS for phone ownership verification, without an email fallback. Email verification remains a separate Cognito operation.

Repeated signup attempts could replace the stored pending identity, potentially making a code belong to a different request. Pending identities now survive retries and delivery failures; concurrent signup requests are coalesced. Verification and resend requests are serialized. The screen retains its form and distinguishes mismatched codes, expired codes, missing signup sessions and delivery failures instead of calling every failure an invalid OTP. These findings explain possible failure paths; they do not establish which individual request caused the reported error.

US/Canada number input also normalizes a pasted leading country code to avoid duplicating +1.

## Registration availability

Cognito public customer self-signup is enabled. This does not mean every country can complete registration. The US toll-free sender is PENDING, and its registration is REQUIRES_UPDATES; its latest version is a draft after earlier denied submissions. US/Canada signup is therefore explicitly unavailable in testing, with a clear notice and a backend guard. The public configuration reports SMS only, WhatsApp disabled and `nanpSmsReady=false`.

The AWS SMS account is outside the SMS sandbox. Custom SES email sending is still in the SES sandbox; Cognito uses its own default email configuration. Neither setting establishes successful delivery to every destination.

Correct and resubmit the US toll-free registration in AWS End User Messaging SMS. After approval and sender activation, validate delivery and code confirmation with a controlled test before enabling the US/Canada readiness flag. No registration submission, customer account creation, outbound OTP or existing-user deletion was performed during this review.

## Validation and deployment

- 96 shared backend tests and 85 handler tests passed (181 total), including backend type checking.
- 95 customer tests passed; focused signup/session/widget tests passed. Analysis reported no errors or warnings.
- Both release web builds passed. Testing backend reached UPDATE_COMPLETE.
- Customer hosting job 31 and admin job 9 succeeded; deployed JavaScript hashes match the release artifacts and both sites return HTTP 200.
- Testing payment initiation remains disabled. Existing payment configuration, main, Flutterwave settings and shared hosting rules were preserved. Feature hosting job remains 104.

This verifies the code and deployed configuration, not end-to-end US SMS delivery. The earlier iOS association redirect limitation remains documented in the testing deployment report.
