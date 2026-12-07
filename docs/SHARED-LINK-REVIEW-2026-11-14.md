# Shared agreement link correction — 14 November 2026

The supplied testing link PL6T-JVRV-UKXK is AWAITING_RECIPIENT, has no acceptedAt, has not been revoked, and has only an OPENED event. Its buyer and seller were both assigned at creation. The recipient confirmed that they were opening it from a different Cleer account from the assigned seller.

The join handler incorrectly treated two existing participants as proof that a single-use link had already been accepted. It also labelled every model update error as LINK_ALREADY_USED. Neither is reliable evidence of acceptance.

Corrections:

- Preassignment to another account returns LINK_ASSIGNED_TO_OTHER_ACCOUNT while the invitation remains unaccepted. An accepted invitation reserved for another account remains unavailable as already used.
- The customer screen explains the account mismatch without a scam/report implication. The intended recipient must use the assigned account, or the sender must create a corrected agreement; the existing payout destination and account binding are preserved.
- Claims use an explicit conditional GraphQL mutation. The condition checks status, participant count, counterparty assignment and the invitation lock/expiry/revocation snapshot. A generic options object on model.update is no longer relied upon to carry the condition.
- Failed or ambiguous writes re-read the current agreement. A completed claim by the same account is resumable; otherwise failures remain retryable unless the current assignment actually belongs to another account.

Validation: backend type checks and 288 backend tests passed (138 shared, 150 handler tests), including four new invitation regression cases. All 131 customer tests passed, plus the focused link error-classification test. Testing-only deployments are recorded below after completion. No customer agreement, payout destination, acceptance flag or account assignment was manually changed.

Deployment complete: testing backend pipeline exited 0; customer hosting job 39 SUCCEED, published hash matches the release build. Other hosting branches unchanged. A deployed handler check of the supplied link returned LINK_ASSIGNED_TO_OTHER_ACCOUNT without acceptance. A consistent database read confirmed status, participants, buyer/seller IDs, bank details and acceptedAt are unchanged.
