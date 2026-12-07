# International email signup

Deployed to testing on 13 November 2026: backend UPDATE_COMPLETE; customer hosting job 34. Email signup is enabled independently of US SMS readiness. WhatsApp is shown but cannot send until the direct-Meta account is configured and accepted; see WHATSAPP-DIRECT-META.md for the subsequently deployed, disabled staff inbox. Main and payment configuration were not changed for this follow-up.

## Verification and identity

The public `emailSignup` mutation starts, confirms or resends a short-lived session. The server creates a random native Cognito username with notifications suppressed and both contact-verification flags false. It requests Cognito email-attribute verification; confirmation uses `VerifyUserAttribute`, never an administrative verified=true update. Only successful email proof releases bootstrap credentials to the app for the existing password/KYC onboarding.

Email verification does not verify the supplied phone. Users sign in with email until phone ownership is verified. Profile creation resolves native contact attributes using Cognito `GetUser`, since normal app access tokens omit those attributes. Server-written phone proof controls phone badges, discovery and phone-locked agreement claims. Legacy profiles without the new explicit flag retain compatibility. Existing KYC and payment rules still apply.

## Session controls

Random 256-bit client handles; server-generated identity names; KMS envelope encryption of private session credentials plus customer-managed DynamoDB encryption; ten-minute enforced expiry and TTL cleanup; at most five confirmation attempts; 45-second resend cooldown. Repeated completed confirmation does not reset a user-chosen password. Interrupted confirmation leases resume without replacing the identity or code.

Rate limits include five starts per email/phone per hour, 30 per IP per ten minutes, 120 requests per minute globally and ten deliveries per minute. Testing additionally caps delivery at **40 per day**; this is a testing guard, not production capacity. TTL cleanup deletes matching unverified pending identities only; failures enter an encrypted 14-day dead-letter queue. Do not log OTPs, bootstrap credentials or encrypted session plaintext.

## Validation and remaining checks

199 backend tests and 104 customer tests passed; customer release build succeeded. Deployed checks verified session expiry, rejection of unverified contact profiles, access-token contact lookup, email-verified/phone-unverified profile creation and KMS decryption. Suppressed isolated test identities and the temporary profile were removed. No actual OTP or customer email was sent. A real inbox/code/resend/password-completion check remains necessary before claiming full delivery validation.

Refresh testing, choose Email and request a new code; do not reuse an earlier SMS code or expired signup session. Cognito currently uses its default email sender. WhatsApp needs a securely configured delivery provider. US SMS remains disabled pending approval, sender activation and controlled acceptance tests. Do not route email codes through the phone-verification trigger.
