# Agreement flow, KYC and global onboarding: question-by-question review

Reviewed 15 November 2026 against the current workspace and the supplied three-page strategy PDF. This is a code-based review, not a new live provider certification. The document's suggested rules are treated as proposals; this review does not adopt or implement them. No application code, cloud resources or production configuration was changed for this review.

The document contains 22 explicit questions. Its main policy changes are a zero-transaction unverified tier, mandatory KYC before create/accept, and dispute-only exits after funding. The current application deliberately retains cumulative transactions below ₦10,000 for unverified accounts and multiple funded cancellation paths. These decisions must be settled before implementing the strategy.

## 1. Accept first, fund later

### 1. Should the sender pay only after the recipient accepts?

**Answer:** Yes for buyer-created “Send funds” agreements, and this sequence is already enforced at the payment entrypoint. `assertPayable` requires `AWAITING_FUNDING`, buyer ownership, seller acceptance and a real seller/payout destination. Seller acceptance sets a 48-hour `payBy`. Seller-published links/listings are a standing offer and use a pre-accepted checkout path.

**Gap:** Legacy pay-first states remain supported. The policy must distinguish new agreements from already-funded historical records; changing only frontend buttons would be insufficient.

Evidence: [payment eligibility](../amplify/functions/shared/payment-eligibility.ts#L7), [seller acceptance](../amplify/functions/shared/cancel.ts#L272), [seller checkout](../amplify/functions/shared/seller-checkout.ts#L10).

### 2. Are gateway fees zero when either party cancels/rejects before payment?

**Answer:** An agreement cancelled before any provider collection/payment initiation should have no collection transaction fee. The unpaid cancellation path does not need to call a payment gateway merely to close an unfunded agreement.

**Qualification:** Code review cannot certify a gateway's commercial charges for every API operation. An initiated bank-transfer/card payment can settle after a cancellation, so “before payment” must mean no collection was initiated/collected, not merely that a webhook has not arrived. Late/duplicate collections are routed into review rather than reopening a closed agreement.

Evidence: [cancellation](../amplify/functions/shared/cancel.ts#L158), [late collections](../amplify/functions/shared/collection-refresh.ts#L35).

### 3. Is account debit/negative balance unnecessary?

**Answer:** It is unnecessary for genuinely unfunded cancellations. It is **already implemented as fee recovery** for certain funded outcomes: a buyer is made whole and the fee can be deducted from the seller's subsequent payout. That is a recovery ledger, not authorization to debit any bank account automatically.

**Decision needed:** Keep or remove funded fee recovery separately from free pre-funding cancellation. Do not remove existing recovery records or historical obligations merely because the new flow charges later.

Evidence: [fee rules](../amplify/functions/shared/rules.ts#L74), [refund worker](../amplify/functions/process-refund/handler.ts#L78), [payout deductions](../amplify/functions/shared/cancel.ts#L353).

### 4. Once funded, can agreements no longer be cancelled or rejected?

**Current answer:** No. The current server supports funded mutual cancellation, seller-requested cancellation and qualifying non-delivery cancellation. This is intentional behavior, not just an obsolete UI button.

**Advice:** Prevent unilateral rejection of funded obligations. Decide explicitly whether to retain mutual cancellation before dispatch or move every funded exit through a case/dispute. Retaining a controlled mutual exit can avoid unnecessary dispute workload. The document's stricter rule would require a product-policy change across server actions, UI, rules, sweeper and admin workflows.

Evidence: [allowed states](../amplify/functions/shared/agreement-state.ts#L4), [cancel options](../amplify/functions/shared/cancel.ts#L89).

### 5. Can active agreements only be disputed?

**Current answer:** No. They can complete and release funds, and the funded cancellation routes above also exist. For a buyer after shipment, the current cancellation policy directs them to a dispute.

**Advice:** Phrase this as “contested exits after dispatch require a dispute,” or deliberately adopt “all funded exits require a case.” Completion, delivery confirmation and release must remain available.

Evidence: [shipping/cancellation rules](../amplify/functions/shared/cancel.ts#L35), [funded cancel options](../amplify/functions/shared/cancel.ts#L108).

### 6. Does a buyer-winning dispute refund the gateway fee too?

**Current answer:** The `DISPUTE_BUYER` policy refunds the full recorded paid amount, including the collection fee when that fee is included in the payment, and creates seller fee recovery. Mutual cancellation normally retains the fee; admin refunds can choose fee handling.

**Important distinction:** This is Cleer making the buyer whole under its policy. The code assumes the gateway does not return its fee; it does not prove a gateway-funded reimbursement. Confirm provider terms, how seller liability is established, and who absorbs unrecoverable fees before promising fee-inclusive refunds.

Evidence: [fee policy and calculation](../amplify/functions/shared/rules.ts#L68), [fee recovery creation](../amplify/functions/process-refund/handler.ts#L96).

## 2. Funding wait and consequences

### 7. Is there a maximum time to fund after acceptance?

**Answer:** Yes: 48 hours after acceptance. The payment entrypoint rejects a new attempt after `payBy`; the scheduled cancellation sweep closes expired agreements. Seller acceptance itself ordinarily has a 72-hour window.

**Gap:** Closure runs on a schedule, not necessarily at the exact deadline second. Define treatment of payments initiated before expiry but confirmed afterwards, and show a clear countdown.

Evidence: [time limits](../amplify/functions/shared/rules.ts#L14), [payment expiry gate](../amplify/functions/shared/payment-eligibility.ts#L14), [expiry sweep](../amplify/functions/shared/cancel.ts#L293).

### 8. What happens if the sender never funds?

**Answer:** The agreement becomes cancelled with `PAY_EXPIRED`; both sides receive activity notifications. The buyer message permits starting another agreement. I found no dedicated non-funding trust penalty or automatic suspension tied to this event.

**Advice:** Keep a first genuine expiry free of monetary penalty. Track repeated abuse separately and warn/restrict repeat offenders.

Evidence: [expiry consequences](../amplify/functions/shared/cancel.ts#L303), [trust calculation](../amplify/functions/shared/trust.ts#L2).

### 9. Can the seller withdraw acceptance while waiting?

**Answer:** Before funding, current `cancelNow` eligibility covers the pre-payment states for participants, so an accepted seller can end the agreement instead of waiting indefinitely.

**Gap:** This is cancellation, not a distinct “withdraw acceptance and reopen offer” state. Decide the intended wording and whether an item was ever reserved; I found no demonstrated inventory-reservation guarantee in this path. Handle concurrent collection/late settlement safely.

Evidence: [pre-payment cancel eligibility](../amplify/functions/shared/cancel.ts#L101), [cancel action](../amplify/functions/shared/cancel.ts#L158).

### 10. Should the buyer cancel freely during the wait?

**Current answer:** Yes, genuinely unpaid cancellation is supported without fee recovery.

**Advice:** Retain free cancellation before collection; do not impose a gateway fee that was never incurred. Address repeated time-wasting through warnings, creation limits and review rather than automatic financial penalties.

Evidence: [unpaid fee policy](../amplify/functions/shared/rules.ts#L75), [cancel action](../amplify/functions/shared/cancel.ts#L158).

## 3. Abuse prevention

### 11. What stops fake, never-funded agreements from spamming sellers?

**Current answer:** API-wide per-IP WAF throttling exists, as do authentication, validation, self-dealing/ownership checks and account restrictions at payment time. These are not a complete agreement-spam policy. I found no dedicated create/accept quota, maximum open-unfunded agreements, seller-specific invitation cooldown or non-funding strike mechanism in the reviewed entrypoints.

**Gap and advice:** Add server-side account/device/recipient quotas, open-agreement caps, invitation deduplication, block/report controls and counters for funded-versus-unfunded outcomes. IP throttling alone can be bypassed by distributed accounts and can inconvenience shared networks.

Evidence: [WAF rule](../amplify/backend.ts#L354), [agreement creation](../amplify/functions/client-write/handler.ts#L132), [draft validation](../amplify/functions/shared/agreement-create.ts#L19).

### 12. Should repeated non-funding affect trust or suspension?

**Current answer:** It does not currently affect the displayed trust formula. Trust uses completed deals, identity/business verification, email verification and lost disputes. The risk review system does not itself establish a non-funding enforcement policy.

**Advice:** Yes to a separate abuse/reliability signal after a defined pattern; start with warnings and temporary invitation/creation restrictions. Separate buyer abandonment from provider outages, seller withdrawals and harmless duplicate drafts. Permit review/appeal; do not classify one missed deadline as fraud.

Evidence: [trust formula](../amplify/functions/shared/trust.ts#L2), [shadow risk rules](../amplify/functions/shared/risk-learning.ts#L3).

## 4. Just-in-time KYC and names

### 13. Can a user browse freely with a phone number and unverified name?

**Answer:** The application supports an unverified identity tier and contact-based onboarding, including an email-verification signup path. Contact verification is distinct from identity verification. “Move anywhere freely” overstates access: protected actions, account limits, staff permissions and verified rider/business features still have gates.

**Advice:** Allow read-only browsing and review of invitations before KYC; show names as unverified. Treat email-only signup as email verified, not phone verified.

Evidence: [auth configuration](../amplify/auth/resource.ts#L14), [OTP capabilities](../amplify/functions/shared/otp-routing.ts#L1), [tier limits](../amplify/functions/shared/limits.ts#L9).

### 14. Must KYC run exactly when creating or accepting an agreement?

**Current answer:** No. The current policy permits unverified lifetime volume strictly below ₦10,000, counting both funded participation and concurrent reservations. At/above the remaining threshold, verification is required. Creating a draft/publishing also lacks a universal server-side verified-identity gate.

**Major policy conflict:** A “zero-limit tier” replaces the earlier explicitly requested under-₦10,000 allowance. It has not been implemented and must not be described as current behavior.

**If adopted:** Enforce a central server-side eligibility check on creation/publication, acceptance, link/listing checkout, rider-related agreements and funding, with a payout recheck. Save the intended action and resume it after KYC. A frontend-only screen or a numeric limit of zero is insufficient.

Evidence: [tier rules](../amplify/functions/shared/rules.ts#L7), [strict unverified threshold](../amplify/functions/shared/limits.ts#L27), [atomic reservations](../amplify/functions/shared/volume-reservations.ts#L47), [creation](../amplify/functions/client-write/handler.ts#L132).

### 15. If the NIN name differs, overwrite the name or block for impersonation?

**Current answer:** Successful verification sets the provider-returned legal first/last names, replaces profile first/last names and locks them. However, the signup name is scored first: strong mismatches fail, intermediate mismatches go to manual review. Only the special `Pending Verification` placeholder bypasses name scoring. A different signup name is not automatically treated as confirmed impersonation/frozen.

**Advice:** Preserve display/original names and an audit trail separately from the legal name. If authoritative identity, selfie, liveness and ownership checks succeed, correct the legal name with explicit confirmation; route suspicious cases to review. A typo or nickname alone should not establish fraud.

**Gap:** The existing mismatch gate can prevent the proposed automatic correction from happening at all. The new policy must state when name similarity is advisory, review-triggering or blocking.

Evidence: [name-score gate](../amplify/functions/verify-identity/handler.ts#L103), [legal-name promotion](../amplify/functions/shared/kyc.utils.ts#L5).

## 5. Duplicate identity

### 16. What happens when a NIN is already registered to another account?

**Answer:** Verification checks historical verified identity hashes and a canonical NIN ownership record. A conflicting owner fails verification. Some duplicate paths also create a high-severity exception. A conditional claim prevents two simultaneous requests from successfully claiming the same current canonical identity.

**Gap:** This prevents duplicate verified identity, not every duplicate signup. Separate email/phone accounts can exist before KYC. Legacy data and pepper-rotation records need a deduplication/backfill audit; a support account-recovery path is needed for the legitimate original owner.

Evidence: [duplicate checks](../amplify/functions/verify-identity/handler.ts#L55), [canonical ownership](../amplify/functions/verify-identity/handler.ts#L90), [claim creation](../amplify/functions/shared/identity-policy.ts#L44).

### 17. Should duplicate NINs be blocked completely?

**Answer/advice:** Yes to one verified personal identity owner, while permitting idempotent retries on that same account. Direct the person to account recovery rather than disclosing another account's private details. A business/team membership model can support multiple authorized business roles without creating multiple personal identities.

**Current support:** Canonical NIN deduplication already covers NIN and BVN verification when the BVN provider supplies an authoritative linked NIN. BVN without that link fails closed.

Evidence: [canonical identity mapping](../amplify/functions/shared/identity-policy.ts#L38), [identity-link refusal](../amplify/functions/verify-identity/handler.ts#L84).

## 6. Business accounts

### 18. How should company-named bank accounts be verified?

**Current flow:** Verify the person first; look up CAC BN/RC details, compare the person's name to returned affiliates/directors, upload CAC documents and submit for admin review. Approval stores the registered business name and raises the tier. Payout name checks accept either the personal name or stored business name.

**Gaps:** No demonstrated full beneficial-owner/authorized-signatory mandate workflow or business-wide unique identity claim. Payout matching can fall back to an unverified profile name and does not itself require a verified tier. Saving a destination and matching a bank name are not equivalent to verifying authority to operate that account.

**Advice:** Tie company payout accounts to an approved business entity; require representative KYC, active registry verification, appropriate authority/beneficial-owner evidence, and bank resolution matching that approved entity. Recheck approval/tier/ownership server-side at payout.

Evidence: [KYB submission](../amplify/functions/verify-business/handler.ts#L15), [KYB approval](../amplify/functions/admin-action/handler.ts#L228), [payout name fallback](../amplify/functions/process-payouts/handler.ts#L53).

### 19. Ask Individual/Business upfront, and what steps should follow?

**Current answer:** KYB is a profile upgrade requiring personal identity verification; it is not a complete upfront business-onboarding branch.

**Advice:** Ask when onboarding a seller or adding a company bank account. Individual: contact verification, legal identity/selfie/liveness and own-name bank resolution. Business: those representative checks plus CAC legal entity/status, authorized role, required ownership/mandate evidence, company-bank verification and approval. Buyer-only browsing need not require company documents.

Evidence: [business verification screen](../apps/cleer_user/lib/ui/kyb/widgets/business_verification_screen.dart#L18), [KYB handler](../amplify/functions/verify-business/handler.ts#L19).

## 7. Foreign numbers and NIN

### 20. Can users register with any phone number, including foreign numbers?

**Answer:** International-number entry and normalization are supported, but “any number” is too broad. OTP delivery depends on supported country routes, reachable numbers and active providers. US/Canada SMS is explicitly gated by `NANP_SMS_READY`; email signup is separately enabled; WhatsApp requires its own configured/enabled channel.

**Advice:** Publish supported-country/channel availability. Email verification must not imply ownership of an unverified foreign phone number.

Evidence: [delivery gates](../amplify/functions/shared/otp-routing.ts#L1), [international onboarding](../apps/cleer_user/lib/ui/auth/abroad/abroad_signup_screens.dart#L373).

### 21. Must everyone provide a Nigerian NIN when creating/accepting?

**Current answer:** No. Below-threshold unverified transactions remain allowed, and the verifier supports NIN or BVN-plus-selfie. Successful BVN verification must resolve to a canonical NIN, but this is different from requiring the user to enter a NIN directly.

**Decision needed:** Choose NIN-only input or permit BVN with authoritative NIN linkage; separately decide zero-limit versus the existing allowance. Configure a real identity provider and its liveness/evidence endpoints. The default provider is mock, which is deliberately rejected in production business mode, so an adapter in source is not proof of operational verification.

Evidence: [NIN/BVN branch](../amplify/functions/verify-identity/handler.ts#L31), [identity provider guard](../amplify/functions/shared/providers/identity-provider.ts#L90), [Dojah liveness configuration](../amplify/functions/shared/providers/dojah.ts#L47).

### 22. Does foreign-number signup plus NIN mean Nigerian citizens only can transact?

**Answer:** No. A phone country code is not a citizenship check, and NIN is available to Nigerian citizens **and eligible legal residents**. The current code has no separate citizenship gate. It also retains the under-₦10,000 allowance.

**Advice:** If the intended rule is “adults who can complete supported Nigerian identity and payout-bank verification,” say that explicitly. “Nigerian citizens only” would be a separate eligibility policy and needs an actual citizenship verification/control, not an inference from NIN possession.

Primary sources: [NIMC eligibility](https://nimc.gov.ng/NIN), [NCC explanation that NIN does not confer citizenship](https://ncc.gov.ng/frequently-asked-questions/foreigners-living-nigeria-or-visiting-abroad). The code checks adulthood using provider DOB; it does not establish citizenship.

## Concrete bugs and priority gaps

1. **P1 — Legacy cancellation detection is unreachable.** `cancelOptions` assigns `tx = null` for every pre-payment status, including `AWAITING_RECIPIENT`, then defines `legacyPaidUnaccepted` using that same status and `!!tx`. That expression cannot be true. Legacy fee/rejection behavior and UI options can therefore be misclassified. This needs a migration-aware payment lookup and regression coverage before removing legacy behavior. Evidence: [cancel.ts](../amplify/functions/shared/cancel.ts#L92).
2. **P1 — CAC “active” substring bug.** `/active/i.test(cac.status)` accepts `INACTIVE`. Replace it with an explicit provider-normalized status allowlist and test inactive/suspended/unknown cases. Evidence: [verify-business handler](../amplify/functions/verify-business/handler.ts#L35).
3. **P1 — Mandatory KYC is not an end-to-end invariant.** Creation has no universal verified-tier gate; acceptance is amount-limit-based; payout name matching can use unverified names. These are incompatible with a mandatory-KYC proposal. Evidence: [creation](../amplify/functions/client-write/handler.ts#L132), [limits](../amplify/functions/shared/limits.ts#L27), [payouts](../amplify/functions/process-payouts/handler.ts#L53).
4. **P1 — Live identity readiness is unproven by source.** Production rejects mock. Complete/validate real provider contracts, linked NIN, DOB, selfie and liveness evidence, error handling and recovery; do not replace missing evidence with success. Evidence: [provider guard](../amplify/functions/shared/providers/identity-provider.ts#L90).
5. **P1 — KYB approval needs stronger invariants.** `kyb.approve` promotes the stored record without an explicit allowed-current-status check, fresh active-registry check or automatic mandate/beneficial-owner verification in that handler. Human review remains important, but repeatable server checks should enforce the policy. Evidence: [admin KYB approval](../amplify/functions/admin-action/handler.ts#L228).
6. **P2 — Non-funding abuse controls are incomplete.** Dedicated creation caps, repeated-expiry counters, warnings, seller blocking, enforcement/appeal policy and reliability scoring are missing from the reviewed agreement flow. General WAF throttling is present.
7. **P2 — Refund fee funding and liability need an explicit approved policy.** Current code retains seller recovery. The new strategy cannot simultaneously promise fee-inclusive refunds and assume no recovery/funding source is needed.
8. **P2 — Transition and timing specification needs consolidation.** New versus legacy agreements, late payment after expiry/withdrawal, seller standing offers, cancel versus withdraw acceptance, inventory reservation and new zero-tier messaging need one consistent server/UI/support specification.

Suggested decision order: unverified allowance versus zero-limit; funded cancellation policy; fee-inclusive refund liability; supported identity routes; eligible countries/residency/citizenship; business authorization evidence; then implementation and controlled provider/multi-account tests.
