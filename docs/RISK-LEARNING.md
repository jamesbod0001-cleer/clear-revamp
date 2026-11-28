# Risk review and ML readiness

Implemented locally on 12 November 2026. No trained model, training job, automated account restriction, or payment decision is enabled. Existing payment and verification rules retain their authority.

## Staff workflow

1. In Admin → Risk, a staff member with `risk.manage` selects **Assess in shadow** on an existing case. The audited action records an immutable rule snapshot. Identical snapshots are idempotent within a UTC day.
2. The panel displays a review priority and explicit reason codes. The weights are provisional queue heuristics, not calibrated fraud probabilities. Case type, severity and overdue review time influence priority; queue age is not fraud evidence.
3. Resolve the underlying case through the existing exception workflow, documenting the evidence.
4. Open **Review outcome**, supply evidence references and an explanation, then record **Confirmed fraud**, **Legitimate**, or **Inconclusive**. A label is an investigator conclusion, not automatically established truth.
5. Another risk reviewer confirms or rejects the latest label with a reason. Reviewers cannot confirm their own labels or review their own linked customer cases. Sensitive actions retain the existing authentication, permission and audit checks.

Labels and reviews are append-only. A new label supersedes older labels; any latest independent rejection excludes that label. Reopened cases or changed resolutions invalidate prior labels until a fresh outcome is recorded. Records are backend-owned; customers cannot write labels or receive their live-change events.

## Offline preparation

`amplify/functions/shared/risk-learning.ts` exports `buildRiskDataset`. It is an offline preparation helper, not an export endpoint or training service. Callers must supply complete assessment, label, review and current-case records. The helper excludes inconclusive, unconfirmed, conflicting, stale, post-outcome and malformed examples. Missing current-case records fail closed.

Output includes pseudonymous example/group hashes, timestamps, rule version, whitelisted case features and a binary investigator target. It excludes names, account details, free-text evidence and direct case IDs. Pseudonymous data still requires access and retention controls. Do not put credentials or identity documents in evidence-reference fields.

Ava's staff risk review can explain a bounded snapshot of rule priorities. It cannot label cases, approve reviews, train a model or move money.

## Before training a model

These are selected exception cases, not a representative sample of all transactions. Their labels cannot establish an overall fraud rate or justify production thresholds. Collect and audit outcomes over time, assess selection bias and reviewer agreement, and define the intended prediction point before adding a trainer. Split evaluation by customer group and time, prevent repeated case snapshots from inflating metrics, exclude post-outcome features, and measure false positives and recall on representative data. Compare against the rules first. A useful model should initially run in shadow mode with human review and monitoring.

No deployment, main-environment change, payment credential change, or Flutterwave dashboard change was performed for this implementation. Deploying later requires the matching backend schema and admin frontend together.
