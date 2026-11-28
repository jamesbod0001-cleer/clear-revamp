# Cleer message branding

Verification email subject: Cleer verification. Code appears only in the body; the same Cognito verification template covers signup, email attribute verification and password reset. Invitations keep the username and temporary password in the body. SMS verification and MFA messages identify Cleer in the body.

Activity email subject: Cleer account update. Push notification title: Cleer. Event headings and details remain in the body. Notification and statement email display names are normalized to Cleer without replacing their configured sender mailbox. Provider SMS adapters prefix Cleer consistently while retaining configured, registered sender identities.

Full authentication sender branding is pending SES production access. The desired sender is Cleer <notifications@mail.testing.cleerpayments.com>; the existing SES domain has successful DKIM and custom MAIL FROM configuration. AWS rejected configuring this display-name FROM in COGNITO_DEFAULT mode. The failed deployment rolled back. Because SES is in the sandbox, the safe configuration retains Cognito's current default sender and deploys the branded subject/body templates. The custom FROM is gated on explicit CLEER_AUTH_EMAIL_MODE=DEVELOPER after SES production approval. Main identities and hosting are not modified.

SMS display-name availability depends on country/carrier registration. US recipients generally receive messages from registered originating numbers rather than an alphanumeric Cleer name. No sender restrictions are bypassed and no messaging readiness flag is enabled. Consistent branding and authenticated email do not guarantee spam-folder avoidance.

References: https://docs.aws.amazon.com/cognito/latest/developerguide/user-pool-email.html

Validation and deployment: 307 backend tests passed (141 shared and 166 handler tests), with zero failures. Backend synthesis/type checks passed. Safe testing deployment completed successfully on 14 November 2026. Read-back confirmed Cognito remains COGNITO_DEFAULT, email subject is Cleer verification, the code placeholder appears in the body, and SMS MFA/invitation templates identify Cleer. The unused testing SES sending policy from the rejected sender attempt was removed. No customer email/SMS was sent for testing. Custom authentication FROM branding remains pending SES production access.
