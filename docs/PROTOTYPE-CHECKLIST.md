# Prototype walkthrough checklist

Source: `Cleer Prototype.html`, supplied 1 November 2026. **163 steps across 14 groups.**

This is a source traceability inventory, not 163 passing acceptance tests. **Implemented** means a concrete source fix was made, with local checks described in the audit; deployed end-to-end validation is still required. **Mapped** means the owning implementation area was located and reviewed at the group level; the exact state/interaction still needs an acceptance test. **Partial**, **Missing**, **Different**, and **Intentional** call out concrete discrepancies or deliberate deviations. Read [the audit](PROTOTYPE-AUDIT.md) for findings, actual tests and limits. No completion percentage is inferred from mapped screens.

## Onboarding & sign-up

Implementation areas: [apps/cleer_user/lib/ui/auth/](../apps/cleer_user/lib/ui/auth/), [apps/cleer_user/lib/routing/router.dart](../apps/cleer_user/lib/routing/router.dart), [amplify/functions/verify-identity/handler.ts](../amplify/functions/verify-identity/handler.ts).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P001 | Welcome slide 1 | Mapped | Source area located; real end-to-end outcome not verified. |
| P002 | Welcome slide 2 | Mapped | Source area located; real end-to-end outcome not verified. |
| P003 | Welcome slide 3 | Mapped | Source area located; real end-to-end outcome not verified. |
| P004 | Look around first (preview intro) | Mapped | Source area located; real end-to-end outcome not verified. |
| P005 | Phone number | Implemented | Phone-only domestic form before OTP; live signup acceptance outstanding. |
| P006 | SMS code | Mapped | Source area located; real end-to-end outcome not verified. |
| P007 | Enter NIN or BVN + consent | Implemented | ID consent and authenticated pre-password verification; missing provider evidence blocks completion. |
| P008 | “Is this you?” · locked legal name | Partial | Legal-name locking exists; exact pre-selfie confirmation sequence is not established. |
| P009 | Selfie match | Implemented | Finite real face/liveness evidence required; malformed or absent evidence fails closed. |
| P010 | Blocked · under 18 | Implemented | Exact adult-age gate using strict provider DOB and Lagos date; boundary regression tests. |
| P011 | Blocked · NIN already used | Implemented | Atomic canonical NIN claim for both ID routes; BVN without full provider-linked NIN is blocked. |
| P012 | Blocked · selfie mismatch | Mapped | Source area located; real end-to-end outcome not verified. |
| P013 | “This isn’t me” | Mapped | Source area located; real end-to-end outcome not verified. |
| P014 | Create password | Implemented | Password follows identity verification; temporary session resumes setup. |
| P015 | Welcome + setup checklist | Mapped | Source area located; real end-to-end outcome not verified. |
| P016 | New user home | Mapped | Source area located; real end-to-end outcome not verified. |
| P017 | Sign up from an invite link | Mapped | Source area located; real end-to-end outcome not verified. |
| P018 | Admin: identity integrity cases | Partial | Review queues exist; prototype bulk/device/legacy case actions are not fully established. |

## Nigerians abroad

Implementation areas: [apps/cleer_user/lib/ui/auth/abroad/abroad_signup_screens.dart](../apps/cleer_user/lib/ui/auth/abroad/abroad_signup_screens.dart), [apps/cleer_user/lib/ui/trusted/trusted_person_screens.dart](../apps/cleer_user/lib/ui/trusted/trusted_person_screens.dart), [amplify/functions/bank-check-webhook/handler.ts](../amplify/functions/bank-check-webhook/handler.ts).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P019 | Phone screen · “Live outside Nigeria?” | Mapped | Source area located; real end-to-end outcome not verified. |
| P020 | Country, foreign number & email | Mapped | Source area located; real end-to-end outcome not verified. |
| P021 | Codes by WhatsApp or email | Mapped | Source area located; real end-to-end outcome not verified. |
| P022 | NIN or BVN + selfie (same as at home) | Mapped | Source area located; real end-to-end outcome not verified. |
| P023 | ₦50 bank check | Mapped | Source area located; real end-to-end outcome not verified. |
| P024 | Bank check · name matches | Mapped | Source area located; real end-to-end outcome not verified. |
| P025 | Bank check · wrong name | Mapped | Source area located; real end-to-end outcome not verified. |
| P026 | Face ID + diaspora account rules | Partial | Local biometric prompt where supported plus mandatory server password/MFA release gate; native strict Face ID validation outstanding. |
| P027 | Create password | Implemented | Abroad password follows ID, bank-check and secure-device setup. |
| P028 | Delivery card with London time | Mapped | Source area located; real end-to-end outcome not verified. |
| P029 | Add a trusted person | Mapped | Source area located; real end-to-end outcome not verified. |
| P030 | Delivery with trusted person set | Mapped | Source area located; real end-to-end outcome not verified. |
| P031 | Trusted person’s SMS link | Mapped | Source area located; real end-to-end outcome not verified. |
| P032 | Trusted person reports a problem | Mapped | Source area located; real end-to-end outcome not verified. |
| P033 | Back in the app · trusted person approved | Mapped | Source area located; real end-to-end outcome not verified. |

## Cancel & refund

Implementation areas: [apps/cleer_user/lib/ui/cancel/cancel_widgets.dart](../apps/cleer_user/lib/ui/cancel/cancel_widgets.dart), [amplify/functions/shared/cancel.ts](../amplify/functions/shared/cancel.ts), [amplify/functions/process-refund/handler.ts](../amplify/functions/process-refund/handler.ts).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P034 | Buyer starts · waiting for seller | Mapped | Source area located; real end-to-end outcome not verified. |
| P035 | Seller accepts or declines | Mapped | Source area located; real end-to-end outcome not verified. |
| P036 | Seller accepted · buyer pays | Mapped | Source area located; real end-to-end outcome not verified. |
| P037 | Pay sheet · fee isn’t refundable | Mapped | Source area located; real end-to-end outcome not verified. |
| P038 | Paid · buyer asks to cancel | Mapped | Source area located; real end-to-end outcome not verified. |
| P039 | Seller asked · buyer replies | Mapped | Source area located; real end-to-end outcome not verified. |
| P040 | Over ₦50k · Cleer review | Mapped | Source area located; real end-to-end outcome not verified. |
| P041 | Seller cancels · buyer gets full refund | Mapped | Source area located; real end-to-end outcome not verified. |
| P042 | Buyer cancels · fee kept | Mapped | Source area located; real end-to-end outcome not verified. |
| P043 | Shipped · buyer must use Problem | Mapped | Source area located; real end-to-end outcome not verified. |
| P044 | No reply in 24h → dispute | Mapped | Source area located; real end-to-end outcome not verified. |
| P045 | Delivery overdue · full refund | Mapped | Source area located; real end-to-end outcome not verified. |
| P046 | Seller · fee recovered from next payout | Mapped | Source area located; real end-to-end outcome not verified. |

## Log in & access

Implementation areas: [apps/cleer_user/lib/routing/router.dart](../apps/cleer_user/lib/routing/router.dart), [apps/cleer_user/lib/ui/auth/quick_unlock/widgets/quick_unlock_screen.dart](../apps/cleer_user/lib/ui/auth/quick_unlock/widgets/quick_unlock_screen.dart), [apps/cleer_user/lib/ui/preview/guest_gate.dart](../apps/cleer_user/lib/ui/preview/guest_gate.dart).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P047 | Log in | Mapped | Source area located; real end-to-end outcome not verified. |
| P048 | Returning user · biometric unlock | Mapped | Source area located; real end-to-end outcome not verified. |
| P049 | Guest preview home | Mapped | Source area located; real end-to-end outcome not verified. |
| P050 | Guest tries to pay → sign-up prompt | Mapped | Source area located; real end-to-end outcome not verified. |
| P051 | Legacy user without NIN | Mapped | Source area located; real end-to-end outcome not verified. |
| P052 | Win-back (dormant user) | Mapped | Source area located; real end-to-end outcome not verified. |

## Buyer: send funds

Implementation areas: [apps/cleer_user/lib/ui/agreements/create_agreement/](../apps/cleer_user/lib/ui/agreements/create_agreement/), [apps/cleer_user/lib/ui/payment_orchestrator/](../apps/cleer_user/lib/ui/payment_orchestrator/), [amplify/functions/flutterwave-webhook/handler.ts](../amplify/functions/flutterwave-webhook/handler.ts).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P053 | Home | Mapped | Source area located; real end-to-end outcome not verified. |
| P054 | Amount & category | Mapped | Source area located; real end-to-end outcome not verified. |
| P055 | Who & what | Implemented | Real server trust score/date or explicit unavailable state; no fabricated 100. |
| P056 | Review & fee split | Implemented | Real trust data and corrected payout fee arithmetic; processor round-trip outstanding. |
| P057 | Choose payment method | Mapped | Source area located; real end-to-end outcome not verified. |
| P058 | Card details | Different | Hosted provider checkout replaces native card entry. |
| P059 | Card PIN | Different | Provider-hosted authorization rather than prototype-native PIN entry. |
| P060 | Card OTP | Different | Provider-hosted authorization rather than prototype-native OTP entry. |
| P061 | Bank transfer (one-time account) | Mapped | Source area located; real end-to-end outcome not verified. |
| P062 | USSD | Mapped | Source area located; real end-to-end outcome not verified. |
| P063 | OPay | Missing | Not selectable: checkout option is commented out. |
| P064 | Payment failed | Mapped | Source area located; real end-to-end outcome not verified. |
| P065 | Confirming payment | Mapped | Source area located; real end-to-end outcome not verified. |
| P066 | Funds secured · share link | Mapped | Source area located; real end-to-end outcome not verified. |
| P067 | Link security settings | Mapped | Source area located; real end-to-end outcome not verified. |
| P068 | Admin: transactions | Mapped | Source area located; real end-to-end outcome not verified. |

## Seller: request payment

Implementation areas: [apps/cleer_user/lib/ui/agreements/](../apps/cleer_user/lib/ui/agreements/), [amplify/functions/join-agreement/handler.ts](../amplify/functions/join-agreement/handler.ts).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P069 | Amount | Mapped | Source area located; real end-to-end outcome not verified. |
| P070 | Who & what · milestones | Mapped | Source area located; real end-to-end outcome not verified. |
| P071 | Review | Mapped | Source area located; real end-to-end outcome not verified. |
| P072 | Request sent | Mapped | Source area located; real end-to-end outcome not verified. |
| P073 | Waiting for buyer · reminder | Mapped | Source area located; real end-to-end outcome not verified. |
| P074 | Milestone transaction | Mapped | Source area located; real end-to-end outcome not verified. |

## Accept & pay a request

Implementation areas: [apps/cleer_user/lib/ui/agreements/accept_agreement/](../apps/cleer_user/lib/ui/agreements/accept_agreement/), [apps/cleer_user/lib/ui/payment_orchestrator/](../apps/cleer_user/lib/ui/payment_orchestrator/).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P075 | Request needs your action | Mapped | Source area located; real end-to-end outcome not verified. |
| P076 | Choose how to pay | Mapped | Source area located; real end-to-end outcome not verified. |
| P077 | Pay by card | Different | Hosted card flow exists; live callback/webhook round-trip not exercised. |
| P078 | Funds secured | Mapped | Source area located; real end-to-end outcome not verified. |

## Shared links & safety

Implementation areas: [apps/cleer_user/lib/ui/security/verify_link/](../apps/cleer_user/lib/ui/security/verify_link/), [amplify/functions/preview-agreement/handler.ts](../amplify/functions/preview-agreement/handler.ts), [amplify/functions/join-agreement/handler.ts](../amplify/functions/join-agreement/handler.ts).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P079 | Verify a link | Mapped | Source area located; real end-to-end outcome not verified. |
| P080 | Fake link detected | Mapped | Source area located; real end-to-end outcome not verified. |
| P081 | Genuine link | Mapped | Source area located; real end-to-end outcome not verified. |
| P082 | Open shared link · preview | Mapped | Source area located; real end-to-end outcome not verified. |
| P083 | Confirm with code | Mapped | Source area located; real end-to-end outcome not verified. |
| P084 | Full details & accept | Mapped | Source area located; real end-to-end outcome not verified. |
| P085 | Locked to someone else | Mapped | Source area located; real end-to-end outcome not verified. |
| P086 | Admin: risk & links | Mapped | Source area located; real end-to-end outcome not verified. |

## Delivery & release

Implementation areas: [apps/cleer_user/lib/ui/delivery/](../apps/cleer_user/lib/ui/delivery/), [amplify/functions/delivery-action/handler.ts](../amplify/functions/delivery-action/handler.ts), [amplify/functions/evaluate-deadlines/handler.ts](../amplify/functions/evaluate-deadlines/handler.ts).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P087 | Item delivered · action card | Mapped | Source area located; real end-to-end outcome not verified. |
| P088 | Seller ships · courier | Mapped | Source area located; real end-to-end outcome not verified. |
| P089 | Seller ships · own rider | Mapped | Source area located; real end-to-end outcome not verified. |
| P090 | Seller ships · rider on a basic phone | Mapped | Source area located; real end-to-end outcome not verified. |
| P091 | Seller ships · bus park | Mapped | Source area located; real end-to-end outcome not verified. |
| P092 | Seller ships · meet in person | Mapped | Source area located; real end-to-end outcome not verified. |
| P093 | Tracking · courier | Mapped | Source area located; real end-to-end outcome not verified. |
| P094 | Tracking · rider live map | Implemented | Opt-in embedded map uses actual GPS and timestamps; expiring smartphone rider page provides real location updates. |
| P095 | Rider’s SMS-link page | Mapped | Source area located; real end-to-end outcome not verified. |
| P096 | Rider on USSD (basic phone) | Mapped | Source area located; real end-to-end outcome not verified. |
| P097 | Bus parcel · collect at park | Mapped | Source area located; real end-to-end outcome not verified. |
| P098 | Problem at the park · unboxing video | Mapped | Source area located; real end-to-end outcome not verified. |
| P099 | Problem reported late · admin review | Mapped | Source area located; real end-to-end outcome not verified. |
| P100 | Buyer goes silent · auto-release | Mapped | Source area located; real end-to-end outcome not verified. |
| P101 | Meetup · check-in | Mapped | Source area located; real end-to-end outcome not verified. |
| P102 | Delivered · inspect | Mapped | Source area located; real end-to-end outcome not verified. |
| P103 | Transaction chat | Mapped | Source area located; real end-to-end outcome not verified. |
| P104 | Release funds | Implemented | Buyer-only release gateway with fresh password/MFA; biometric prompt where supported; two-hour server delay retained. |
| P105 | Released · rate the seller | Mapped | Source area located; real end-to-end outcome not verified. |
| P106 | Admin: deliveries | Mapped | Source area located; real end-to-end outcome not verified. |

## Disputes

Implementation areas: [apps/cleer_user/lib/ui/disputes/](../apps/cleer_user/lib/ui/disputes/), [amplify/functions/dispute-action/handler.ts](../amplify/functions/dispute-action/handler.ts), [apps/cleer_admin/lib/ui/pages/disputes_page.dart](../apps/cleer_admin/lib/ui/pages/disputes_page.dart).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P107 | Report an issue | Mapped | Source area located; real end-to-end outcome not verified. |
| P108 | Issue reported | Mapped | Source area located; real end-to-end outcome not verified. |
| P109 | Dispute under review | Mapped | Source area located; real end-to-end outcome not verified. |
| P110 | Admin: decide disputes with Copilot | Implemented | Read-only redacted Copilot with cited sources, chain checks and explicit rules fallback; live model inference outstanding. |
| P111 | Admin: exceptions queue | Mapped | Source area located; real end-to-end outcome not verified. |

## Transactions & activity

Implementation areas: [apps/cleer_user/lib/ui/agreements/agreements/](../apps/cleer_user/lib/ui/agreements/agreements/), [apps/cleer_user/lib/ui/home/activity_timeline/](../apps/cleer_user/lib/ui/home/activity_timeline/).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P112 | All ongoing | Mapped | Source area located; real end-to-end outcome not verified. |
| P113 | Needs your action | Mapped | Source area located; real end-to-end outcome not verified. |
| P114 | Completed & closed | Implemented | All closed states included; search fetches every page; guarded load-more and live closed-state updates. |
| P115 | Cancelled transaction | Mapped | Source area located; real end-to-end outcome not verified. |
| P116 | Activity inbox | Mapped | Source area located; real end-to-end outcome not verified. |
| P117 | Trust score explained | Mapped | Source area located; real end-to-end outcome not verified. |

## Grow & earn

Implementation areas: [apps/cleer_user/lib/ui/referrals/](../apps/cleer_user/lib/ui/referrals/), [apps/cleer_user/lib/ui/payment_links/](../apps/cleer_user/lib/ui/payment_links/), [apps/cleer_user/lib/ui/storefront/](../apps/cleer_user/lib/ui/storefront/), [amplify/functions/growth-action/handler.ts](../amplify/functions/growth-action/handler.ts).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P118 | Refer & earn | Mapped | Source area located; real end-to-end outcome not verified. |
| P119 | Referral terms | Mapped | Source area located; real end-to-end outcome not verified. |
| P120 | Payment links | Mapped | Source area located; real end-to-end outcome not verified. |
| P121 | Create a payment link | Mapped | Source area located; real end-to-end outcome not verified. |
| P122 | Link detail · QR & embed | Mapped | Source area located; real end-to-end outcome not verified. |
| P123 | Buyer checkout page | Mapped | Source area located; real end-to-end outcome not verified. |
| P124 | Storefront | Mapped | Source area located; real end-to-end outcome not verified. |
| P125 | Edit a store item | Mapped | Source area located; real end-to-end outcome not verified. |
| P126 | Seller badge | Mapped | Source area located; real end-to-end outcome not verified. |
| P127 | Cleer Levels | Mapped | Source area located; real end-to-end outcome not verified. |
| P128 | Wallet (coming soon) | Intentional | Disabled wallet/waitlist matches intended availability. |

## Profile, ID & settings

Implementation areas: [apps/cleer_user/lib/ui/profile/](../apps/cleer_user/lib/ui/profile/), [apps/cleer_user/lib/ui/kyc/](../apps/cleer_user/lib/ui/kyc/), [apps/cleer_user/lib/ui/kyb/](../apps/cleer_user/lib/ui/kyb/), [apps/cleer_user/lib/ui/statements/](../apps/cleer_user/lib/ui/statements/).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P129 | Profile | Mapped | Source area located; real end-to-end outcome not verified. |
| P130 | Verify ID · personal | Mapped | Source area located; real end-to-end outcome not verified. |
| P131 | Enter NIN or BVN | Mapped | Source area located; real end-to-end outcome not verified. |
| P132 | ID selfie | Mapped | Source area located; real end-to-end outcome not verified. |
| P133 | ID verified | Mapped | Source area located; real end-to-end outcome not verified. |
| P134 | Business (CAC) · details | Mapped | Source area located; real end-to-end outcome not verified. |
| P135 | CAC · role | Mapped | Source area located; real end-to-end outcome not verified. |
| P136 | CAC · documents | Mapped | Source area located; real end-to-end outcome not verified. |
| P137 | CAC · under review | Mapped | Source area located; real end-to-end outcome not verified. |
| P138 | Payout bank (name match) | Mapped | Source area located; real end-to-end outcome not verified. |
| P139 | Legal name refresh | Mapped | Source area located; real end-to-end outcome not verified. |
| P140 | Change password | Mapped | Source area located; real end-to-end outcome not verified. |
| P141 | Signed-in devices | Implemented | Real remembered-device inventory/forget and global signout; forget does not revoke existing sessions. |
| P142 | Notifications | Implemented | Preferences persist and affect dispatch; unavailable/unverified channels cannot be enabled; ambiguous sends are not duplicated. |
| P143 | Statements & receipts | Mapped | Source area located; real end-to-end outcome not verified. |
| P144 | Data & privacy | Mapped | Source area located; real end-to-end outcome not verified. |
| P145 | Terms & policies | Mapped | Source area located; real end-to-end outcome not verified. |
| P146 | Support chat with Ada | Mapped | Customer-facing support uses Ada; real inference not tested. |
| P147 | Close account (save offer) | Mapped | Source area located; real end-to-end outcome not verified. |
| P148 | Admin: CAC & ID approvals | Mapped | Source area located; real end-to-end outcome not verified. |

## Admin console

Implementation areas: [apps/cleer_admin/lib/ui/pages/](../apps/cleer_admin/lib/ui/pages/), [amplify/functions/admin-query/handler.ts](../amplify/functions/admin-query/handler.ts), [amplify/functions/admin-action/handler.ts](../amplify/functions/admin-action/handler.ts).

| ID | Prototype step | Assessment | Note |
| --- | --- | --- | --- |
| P149 | Overview & analytics | Implemented | Period selector, daily chart, actual persisted-state funnel and category/payment breakdowns. |
| P150 | Transactions | Mapped | Source area located; real end-to-end outcome not verified. |
| P151 | Deliveries | Mapped | Source area located; real end-to-end outcome not verified. |
| P152 | Disputes | Mapped | Source area located; real end-to-end outcome not verified. |
| P153 | Verification | Mapped | Source area located; real end-to-end outcome not verified. |
| P154 | Support inbox | Mapped | Source area located; real end-to-end outcome not verified. |
| P155 | Exceptions | Mapped | Source area located; real end-to-end outcome not verified. |
| P156 | Risk & links | Mapped | Source area located; real end-to-end outcome not verified. |
| P157 | Team · people | Mapped | Source area located; real end-to-end outcome not verified. |
| P158 | Team · roles & permissions | Mapped | Source area located; real end-to-end outcome not verified. |
| P159 | Team · activity log | Mapped | Source area located; real end-to-end outcome not verified. |
| P160 | Team · insider risk | Implemented | Independent expiring grants, linked-account enforcement, office CIDRs, off-shift alerts and optional fresh staff reauthentication. |
| P161 | View as support agent | Different | Real staff roles govern access; prototype role simulation is not a production impersonation feature. |
| P162 | View as risk analyst | Different | Real role permissions apply; query/navigation coverage added. |
| P163 | View as finance ops | Different | Real role permissions apply; finance dispute reads fixed. |
