# Testing deployment — 12 November 2026

The reviewed backend, customer app and admin app were deployed to the existing testing environment. Deployment completed on 12 November in America/Chicago (13 November UTC).

| Component | Result |
| --- | --- |
| AWS account / region | `682718097244` / `eu-west-1` |
| Backend application / branch | `d13yzvq5dhw2v2` / `testing` |
| Backend stack | `amplify-d13yzvq5dhw2v2-testing-branch-8a7e7bcb99` — `UPDATE_COMPLETE` |
| Hosting application | `d29iuwfag2smf7` |
| Customer release | `testing`, job `30` — `SUCCEED`; https://testing.cleerpayments.com |
| Admin release | `testing-admin`, job `8` — `SUCCEED`; https://testing-admin.d29iuwfag2smf7.amplifyapp.com |
| Customer release SHA-256 | `8cbbb3d09bc021df35564b0991fcefae5f8a66813814465f0a98154e2780536f` |
| Admin release SHA-256 | `ce56cd4db641d58326c8a9d21ff89654eadf75b7ddda8f232b6a64cfd78dbac6` |

Both published JavaScript artifacts matched the local release hashes. Fresh outputs were generated from the testing backend; the existing testing Cognito pool and AppSync endpoint were verified before building.

## Configuration preserved

Testing was already configured for live payment rails with initiation held. `AMPLIFY_DATA_BUSINESS_ENV=prod`, `FLW_PAYMENTS_READY=false`, and hosted cards disabled were preserved. Public app configuration and the deployed proxy/client-write functions confirmed the hold after deployment. This deployment did not enable real payments, rotate payment credentials, modify the merchant dashboard, or initiate a payment.

Main and the feature branch were not deployed. The feature hosting job remained `0000000104`. Shared hosting rewrite rules and console headers were verified unchanged; the testing domain association remains `AVAILABLE` and mapped to `testing`.

Before deployment, testing contained six cancelled agreements and no transaction, payout or refund rows. No customer identities or synthetic financial records were created for deployment verification.

## Checks

The previously reviewed 179 backend tests, 90 customer tests and 19 admin tests passed before deployment. The deployment also completed synthesis, type checking, both fresh web release builds, and CloudFormation updates.

Post-deployment checks passed for both sites, exact release hashes, public app configuration, security headers, Android app links, JSON content type for the iOS association endpoint, rejection of unsigned/forged payment webhooks, and rejection of signed-out financial/support requests and agreement reads.

The initial manual upload omitted `customHttp.yml`, so the security-header checks failed. Re-uploading that file inside each testing artifact fixed the headers without changing app-wide settings. The customer deployment script now includes the file. This artifact mechanism is documented in [AWS's custom-header instructions](https://docs.aws.amazon.com/amplify/latest/userguide/setting-custom-headers.html).

## Remaining check

The iOS association URL `/.well-known/apple-app-site-association` still returns HTTP 301 to its trailing-slash form. Consequently, the smoke suite reports 12 passed checks and one failed non-redirect check. The JSON copy is present, but the shared hosting app lacks an explicit 200 rewrite for this path. No shared rule was added because it would apply to other branches; AWS does not support combining a domain and path in a domain-specific source rule. See [AWS redirect examples](https://docs.aws.amazon.com/amplify/latest/userguide/redirect-rewrite-examples.html).

This deployment does not certify provider settlement, merchant fee configuration, authenticated customer/staff journeys, or real payment outcomes. The controlled acceptance cases in [the payment review](PAYMENT-PROCESSING-REVIEW.md) remain required. Real-payment initiation remains disabled.
