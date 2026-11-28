# Forwarded buyer invitations and bank form — 14 November 2026

This behavior supersedes the earlier preassigned-account-only handling in SHARED-LINK-REVIEW-2026-11-14.md, following the user's instruction that an unpaid buyer invitation may be forwarded to the intended seller after being sent to the wrong account.

## Invitation behavior

Opening or forwarding an unpaid buyer invitation records a view only. The signed-in seller selects their own payout bank and explicitly accepts. The new authenticated acceptBuyerInvitation action validates the share code, expiry/revocation, buyer/seller separation, account limits and payout ownership. A previous unaccepted seller assignment or invited phone does not consume an otherwise valid unpaid invitation.

Acceptance conditionally binds the seller, removes the previous provisional counterparty from agreement participants, and binds the seller's selected payout destination. The condition includes the current invitation code, terms, status, previous assignment and lock settings. Funding stays blocked while milestone access is reconciled; retries resume the same accepting seller. Only after setup completes does the status become AWAITING_FUNDING and notify the buyer. Accepted, cancelled or paid agreements cannot be taken over through forwarding. Declining the open buyer invitation exits without cancelling or consuming it for others. Signed-out recipients are routed through login with account creation available there.

No customer agreement or bank record is manually reassigned. The actual seller must perform acceptance in the app.

## Bank form

The Add account button previously required an empty resolved account name in testing, the inverse of the correct condition. All environments now require a successful current bank/account lookup. Changing the details clears the old result, and lookup-in-progress disables submission. Errors while saving stay in the form instead of dismissing it. Testing no longer overwrites the bank's resolved name with a profile name.

A read-only request through testing's existing Flutterwave configuration returned a bank list with 703 entries. This does not certify a real customer's bank-account resolution or a payout; no account number was sent to the provider for this check, and no funds moved.

## Validation

Backend type checks and 296 tests passed (138 shared and 158 handler tests). The new tests cover forwarding/opening without consumption, wrong payout ownership, competing sellers, revocation, legacy payments, cancellation races and retrying interrupted milestone setup. All 133 customer tests passed, including bank-button enablement, stale lookup invalidation and preserving form input after a saving error. Static checks found no errors or warnings in the changed customer paths.

Testing-only deployment and the isolated deployed-handler check are recorded below after completion. Main, admin hosting, payment readiness and messaging configuration remain outside the requested changes.

## Deployment and controlled AWS evidence

Testing backend pipeline exited 0. Customer hosting job 40 SUCCEED; the published JavaScript SHA-256 matches the built artifact (`e85a5f97cae011957f3e73e01327c6f9e46d9f13f7cf05eba1b72d2d15678d4b`). Main and admin hosting stayed unchanged.

Four checks passed against the deployed handler using isolated synthetic accounts/bank rows: a wrong payout account leaves the invitation unchanged; competing sellers yield one accepting seller with their own payout; that seller can retry safely; another seller cannot replace an accepted agreement. The fixture was removed. No money moved and no outbound messages were requested. This checks the deployed handler and conditional database writes; it does not certify real bank-account ownership or gateway settlement.

The initial controlled run stopped because its synthetic payout record omitted the schema-required currency; the corrected fixture passed. The final server query explicitly selects the invitation fields it needs through its existing API access. A proposed full-table IAM read grant was rejected by automatic review and was not applied; no database permission expansion was needed.
