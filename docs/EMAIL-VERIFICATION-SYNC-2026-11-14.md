# Email-verification status correction — 14 November 2026

Cognito confirmation could succeed while the customer profile continued showing email as unverified. The customer profile repository queried an existing database row instead of invoking the existing server-side syncProfile operation. AuthUseCase then attempted to promote isEmailVerified through a direct model update, which the write guard correctly rejects. The email-confirmation handler also discarded the refreshed AuthState.

The repository now uses server-side syncProfile for both new and existing profiles. That operation obtains current Cognito contact attributes and applies contactRefresh on the server. The client-side verification-field patch was removed. Successful email confirmation and immediate email updates publish the refreshed AuthState and invalidate the profile provider, refreshing badges and setup checks without requiring logout.

Validation: 131 customer tests passed, including new regressions for authoritative profile sync and publishing changed email verification without changing phone verification. Four server contact-verification/caller-contact tests passed. Targeted static analysis found no errors or warnings; six informational style lints remain. Release web build and testing deployment are recorded below when complete.

No administrative verification override, account deletion, OTP replay, main deployment or provider configuration change is involved. Email, phone and identity verification remain separate.

Testing deployment: hosting job 38 SUCCEED. Hosted JavaScript hash matches the release build (`606bcbd9739c2c2e3a7f867b0f222e5f761f80793f942ef4cae41767603ec1fb`). Other hosting branches unchanged.
