# Bank account save review — 14 November 2026

The reported account-name lookup succeeded. Read-only inspection confirmed an existing payout destination for the supplied bank and account number, created on 1 November. It belongs to the previously reported customer email. No customer record was changed during diagnosis.

Payout destinations use a global bank/account composite key. Previously, saving an already registered destination attempted another create and surfaced a generic server error.

The customer repository now reuses an existing destination only when its owner matches the signed-in user. A concurrent duplicate creation is read again and checked against the same owner. A different owner receives an explicit account-linking conflict; bank ownership is never reassigned. Unrelated backend failures remain failures. The form retains entered details on failure.

Validation: six repository regression cases cover new creation, same-owner retry, different-owner rejection, both concurrent outcomes and unrelated backend failure. The bank form regression passes; targeted Flutter analysis reports no issues. This does not authorize moving bank details between separate Cleer accounts.

Published customer testing hosting job 41 successfully. Published JavaScript hash matched the tested build. Main and admin hosting were unchanged; no backend, provider, IAM or bank-ownership changes were deployed. The customer confirmed they were using the same Gmail account as the saved bank record.

Duplicate-person limitation: email verification proves mailbox access, not personal identity or phone ownership. Separate email accounts can exist before identity verification. The identity flow includes canonical NIN claims to prevent a second verified identity, including linked BVN checks. A real configured identity provider is required for genuine verification; testing supports mock evidence. The per-account unverified transaction allowance does not itself establish a per-person allowance.
