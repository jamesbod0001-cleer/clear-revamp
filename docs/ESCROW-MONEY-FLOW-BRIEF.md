# Cleer escrow money-flow brief

Prepared 4 November 2026. Working draft for counsel, a proposed partner bank/MFB and Flutterwave. This describes repository behavior, not a legal opinion, banking confirmation or certification of the deployed service. Company facts and provider arrangements below require confirmation before external use.

## 1. Purpose and proposed role

Cleer provides technology for buyer/seller agreements, payment instructions, delivery evidence, disputes and settlement records. The intended structure is for customer money to remain with an appropriately licensed institution, with Cleer acting as the technology and instruction layer. The actual custody, settlement and safeguarding arrangements must be confirmed with the provider and counsel; API integration alone does not establish those arrangements.

## 2. Company snapshot

| Item | Current information |
| --- | --- |
| Product | Cleer; testing frontend at testing.cleerpayments.com |
| Registered company name, RC number, incorporation date | Not supplied |
| Directors and office address | Not supplied |
| Revenue stage, public launch date, active users and monthly volume | Not supplied; do not infer from test records |
| Typical deal sizes and main customer groups | Founder to supply |
| Payment integration | Flutterwave v4; bank transfer and USSD paths. Optional legacy v3 hosted cards are disabled by default. |
| Provider merchant contract, acquiring/holding bank and settlement destination | Provider/founder to confirm from executed documents |
| CBN licences and partner approvals | Not established by the repository; founder/counsel to confirm |
| Identity provider | Not yet selected, based on project instructions |

Operational instruction: preserve existing sandbox credentials, main resources and Flutterwave dashboard settings. Live initiation was previously held; this local review does not change any environment or activate real payments. Existing configuration must be checked separately before describing any environment as sandbox or live.

## 3. Money flow implemented in the application

1. A buyer or seller creates an agreement with amount, participants, delivery/service terms and applicable release conditions. The buyer-created payment path requires seller acceptance before funding. Chat is gated on the acceptance policy.
2. The buyer initiates a deal-linked payment through Flutterwave. The backend checks account eligibility and reserves both participants' remaining transaction headroom before processor initiation. No free-standing wallet top-up is enabled.
3. A signed webhook triggers a provider API verification. The verified charge must match the agreement/reference, amount and currency before funding is recorded. An app screen, payment screenshot or SMS is not accepted as funding proof. Late payments against cancelled/expired agreements are flagged instead of reopening them.
4. The seller delivers or performs the service. The database tracks the agreement, transaction, delivery evidence, milestones and outstanding payout/refund instructions; these records are not bank accounts.
5. Release depends on the agreement type and evidence. For physical shipments, automatic release requires buyer confirmation or confirmed handover-code evidence; weak proof with a silent buyer is blocked for admin review. Service/digital agreements without a shipment can move to release after their eligible time. A ready milestone can release after 72 hours of buyer silence if the deal is in progress and not blocked or held.
6. A payout worker checks eligible releases every five minutes. It verifies original funding, prior payouts, payout holds and destination-account name before submitting a Flutterwave bank transfer. This is per agreement/milestone, not a promised once-daily seller batch or guaranteed bank-settlement time. A new payout-bank hold is also implemented.
7. Refunds use the provider's refund API against the original charge. This is not evidence that Cleer can choose any buyer bank account as a refund destination. Destination, timing, fees and chargeback treatment require provider confirmation. Ambiguous responses remain pending for reconciliation instead of triggering an immediate duplicate transfer/refund.
8. Disputes can block release and support seller release, buyer refund or a split outcome. Fee deductions and recovery depend on cancellation/dispute reason. Dispute resolution targets are product rules, not a guaranteed maximum time money is held.

```mermaid
flowchart LR
    B[Buyer] -->|Deal-linked payment| F[Flutterwave collection infrastructure]
    F -->|Signed notification and API verification| C[Cleer deal ledger and release rules]
    C -->|Eligible payout or refund instruction| F
    F -->|Bank payout| S[Seller bank account]
    F -->|Original-charge refund| R[Buyer refund through provider]
```

The diagram shows integration boundaries. It does not establish who legally owns the holding account or whether customer funds are segregated. Main and testing use separate application records: copying credentials does not copy webhook delivery to testing, and this brief does not authorize changing the merchant webhook.

### Multi-coin checkout

Cleer has selected Flutterwave for multi-coin buyer checkout. The proposed flow accepts the coins and networks enabled by Flutterwave for Cleer's merchant account, verifies the naira settlement against the individual deal, and uses Cleer's existing delivery, dispute and bank payout flow.

Flutterwave publishes support for USDT, USDC and RLUSD wallet transfers. Its public NGN checkout documentation does not list stablecoins as a payment method. The merchant-specific collection API is unconfirmed. [Flutterwave stablecoin documentation](https://developer.flutterwave.com/docs/payout-outflow/stablecoins) · [Flutterwave checkout methods](https://developer.flutterwave.com/docs/collections-inflow/payment-methods)

For integration, obtain Flutterwave's account-specific documentation and sandbox access for buyer collections. Confirm the enabled coins and networks, how a deal gets a unique payment reference, how confirmed net NGN settlement is verified, and how refunds are linked to the original payment. Keep the checkout option unavailable until those flows can be exercised in testing.

## 4. Fees and timing

| Topic | Repository behavior / outstanding confirmation |
| --- | --- |
| Configured payment fee | 2% calculation, assigned to buyer, seller or split according to agreement terms |
| Separate Cleer service rate | Currently 0 in shared product rules; do not describe the entire 2% as earned Cleer revenue |
| Actual processor fees and merchant settlement | Confirm against Flutterwave contract and statements; configured pricing does not prove external charges or fee segregation |
| Inspection defaults | Standard 24h; Gold/Platinum seller 12h; perishables capped at 2h; meetup 0h; milestone silence 72h. Release still depends on applicable evidence/state rules. |
| Dispute targets | 48h response and 72h decision targets in product rules; confirm operational service levels |
| New bank payout hold | 1 hour from when a seller’s first bank account was saved; 24 hours for a bank added or changed on an account that already had one, or for any new bank after a password reset or number recovery in the last day; staff can end one account's wait early (two people); actual timing also depends on release eligibility, holds and provider outcome |
| Payout processing | Five-minute sweeper; no settlement SLA proven |
| Maximum holding period | No comprehensive contractual hard cap established by this review; specify delivery, disputes, failed payouts, chargebacks and insolvency treatment with partner |

## 5. Custody and control: facts requiring written confirmation

| Question | What can currently be stated |
| --- | --- |
| Which institution legally holds customer money? | Integration is Flutterwave; underlying holder, account title and legal arrangement are unconfirmed. |
| Is there a segregated escrow/trust account? | Not established by source code. Obtain signed agreement and account designation. |
| Can funds settle into Cleer's operating account? | Settlement configuration and actual statements must be checked. Do not claim this never happens without evidence. |
| Who can instruct movement? | Backend uses merchant API credentials for transfers/refunds subject to app rules. Provider-side signing authority, safeguards and access controls require confirmation. |
| Are only earned fees settled to Cleer? | Not established. Confirm provider settlement rules and how customer principal is excluded. |
| What if Cleer ceases operating? | Direct customer repayment, access to records and insolvency treatment require a documented partner arrangement. |
| Is there full reconciliation to safeguarded cash? | A daily job checks recent payout/refund movements against verified charges and flags mismatches/stuck items. It is not a full provider-balance or bank-statement reconciliation of all customer liabilities. |

## 6. Product boundaries

Deal-linked collections, milestone releases, disputes, refunds and bank payouts are implemented. General wallet functionality exists as disabled scaffolding: the backend sets `WALLET_ENABLED=false`, has no named partner and does not implement wallet top-up or withdrawal adapters. The frontend also has a disabled wallet switch and a coming-soon route; do not claim every screen has already removed the word “Wallet.”

Referral and cashback rewards are separate from escrow principal and include reward withdrawal functionality. Disclose their funding source and treatment to the partner; do not omit them from the assessment because general wallet functionality is disabled. Bills, airtime, cards, lending, interest and investment are not enabled by the reviewed money-flow paths.

## 7. KYC, account limits and controls

- PHONE-tier accounts must stay strictly below ₦10,000 cumulative principal, across both buying and selling, including active reservations. Reaching or exceeding ₦10,000 requires an upgrade. Successful volume is not reset by a refund. This is an internal product rule, not an assertion of a regulatory exemption.
- Configured lifetime limits are ₦1,000,000 for NIN tier and ₦20,000,000 for BUSINESS tier. Partner/counsel must approve permitted tiers, evidence and limits.
- Payouts resolve the bank-account name and compare it with the seller's legal/profile or business name. The payout worker can fall back to profile names and does not itself impose a universal verified-identity-tier requirement. Therefore, “every seller completes BVN/NIN verification before payout” is not an accurate present-tense claim.
- A real identity provider is not yet selected. Define verified identity, business authority, bank ownership and exceptions with the partner before making guarantees.
- Implemented controls include funding verification, per-account reservations, restricted/frozen-account checks, payout holds, transfer/refund records and exception queues. These do not by themselves constitute a complete AML programme.
- Founder/counsel must supply AML ownership, monitoring thresholds, suspicious-activity escalation/reporting arrangements, sanctions screening, complaints contacts, privacy notice, retention policy, NDPC status and applicable processing/data locations. This review does not confirm registrations or legal compliance.

## 8. Questions for counsel

1. Given the actual merchant contract and settlement configuration, who holds customer funds and what is Cleer's legal role?
2. What licensed partner structure and approvals are required for conditional settlement, milestones, disputes and rewards?
3. Which party obtains any required collaboration approval, and what evidence must Cleer retain?
4. What escrow, safeguarding, trust, agency or tripartite documents and customer terms are needed?
5. What holding limits, unresolved-dispute process and insolvency protections should apply? Do not assume a duration or balance creates a licensing exemption.
6. What KYC, AML/CFT, consumer-protection, complaints and data-protection obligations apply to each party?
7. Is a regulatory sandbox or future licensing route appropriate for the intended product?

These are unresolved questions for professional review. The template's references to BOFIA or a named enforcement incident have not been independently verified here and should not be presented as legal conclusions.

## 9. Questions and evidence requested from Flutterwave / proposed bank

1. Do executed merchant terms permit conditional holding pending delivery, milestone settlement and dispute freezes? What duration, reserves and chargeback rules apply?
2. Which licensed entity/bank holds the money, in whose name, and with what customer safeguarding and insolvency protections?
3. Can collections settle into a segregated customer-funds account rather than the operating account? How are earned fees separated?
4. What approvals cover this exact use case, and who files any additional approvals?
5. What are collection, payout, refund, reserve and chargeback charges, limits and settlement times?
6. What end-user identity and bank-account verification must precede collection and payout, including low-value transactions?
7. What APIs/reports support complete cash-to-liability reconciliation and recovery from missing notifications?
8. What refund destinations and partial-refund/split-settlement flows are supported?
9. Can an isolated testing merchant use the required rails without modifying the existing main merchant webhook?
10. What onboarding documents, timelines, setup costs, minimum volumes and comparable marketplace references are available?

## 10. Repository evidence

- Product rules: `amplify/functions/shared/rules.ts`, `limits.ts`, `payment-eligibility.ts`, `volume-reservations.ts`.
- Funding and webhook verification: `amplify/functions/flutterwave-webhook/handler.ts`, `amplify/functions/shared/funding-check.ts`.
- Release and settlement: `amplify/functions/evaluate-deadlines/auto-release.ts`, `amplify/functions/process-payouts/handler.ts`, `amplify/functions/process-refund/handler.ts`.
- Schedules and reconciliation: `amplify/backend.ts`, `amplify/functions/reconcile-ledger/handler.ts`.
- Wallet restrictions: `amplify/functions/wallet-action/{resource,handler}.ts`, `amplify/functions/shared/wallet-ledger.ts`, `apps/cleer_user/lib/ui/wallet/widgets/wallet_screen.dart`.

Before sending: supply the missing company facts, attach actual merchant/account documents and a sample settlement reconciliation, and have the responsible professional approve the legal descriptions. No application behavior, credentials, deployment or dashboard setting was changed while preparing this brief.
