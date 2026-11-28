# Sign-up code loop — 14 November 2026

**Reported:** after entering the sign-up code the app returned to the code screen; entering the same code again said it had expired.

**Cause.** Cognito accepted the code (the account was confirmed), but the next step — signing in to the new account with the device-held temporary password — failed. The screen treated that as "try the code again" and left the code box open. A code can only be used once, so the second attempt was rejected as expired. The most likely trigger on the web is a session from another account still present in the browser (Amplify refuses a second sign-in); a profile-sync failure had the same effect. Sign-in results that needed another step were also treated as success.

**Fix (customer app).**
- `beginVerifiedRegistration` signs out any leftover session before signing in, logs the failure reason, and requires a completed sign-in (an unconfirmed account is reported as `SIGNUP_NOT_CONFIRMED`).
- The verify screen remembers that the code was accepted. If the next step fails it shows "Your code was accepted… tap Continue" and retries only the sign-in; it never asks for the code again.
- If Cognito reports a code as expired/used (for example after a reload), the screen tries to continue the signup; if the account is already confirmed it moves on. If it really wasn't confirmed, Cognito sends a fresh code and the screen says so.

**Validation.** Two new regression tests in `test/auth_session_binding_test.dart` (leftover session; unconfirmed account). 152 customer tests pass; analyzer shows no errors or warnings.

**Testing deployment.** Customer web only: hosting job 45 (`testing` on d29iuwfag2smf7) SUCCEED. Live `main.dart.js` SHA-256 matches the build (`ba511990faddf10cf663da695dacdee845590d97c02fef22c15ba7fda811ad27`) and contains the new message. Backend, admin app (`testing-admin`, last job 15) and production untouched. The exact failure on the reported attempt wasn't read from logs.

## Login for existing accounts (follow-up)

- Password login signs out any leftover session before signing in. Previously a session from another account (or one the app already treated as signed out) made Amplify refuse the login.
- Login confirmation for an unconfirmed account: if the account is still unconfirmed after the code step, Cognito sends a fresh code and the screen says so. The same "code accepted, tap Continue" recovery applies.
- Two more tests (154 customer tests pass). Testing deployment: hosting job 46 SUCCEED; live `main.dart.js` SHA-256 `c66ae883fc01c9235b2ad19fd293eeda3ab96dbf49e4647768c7e1d77bec0a48` matches the build. Backend, admin and production untouched.
