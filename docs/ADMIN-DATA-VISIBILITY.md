# Testing admin data visibility · 13 November 2026

## Findings

The deployed testing admin uses the same testing API/user pool as the customer configuration. Read-only inspection found **six Agreement records, three customer User profiles and no Transaction payment records**. The admin Transactions Lambda already returned those six agreements before this fix. No data copy or database reset was needed.

Overview defaulted to the last seven days. All six agreements were outside that window: the seven-day API response contained zero agreements/new accounts, while the 90-day response contained six agreements and three profiles. This explains the zero Overview totals. It does not prove why a browser Transactions screen appeared empty: the server returned six rows. Search/status filters, a stale browser build or layout could affect that screen.

A separate Transactions query gap was confirmed in source: only one page was read and data-service errors were not checked. That gap was fixed without claiming it caused these particular six rows to disappear.

## Changes

- Overview defaults to an explicit **All time** reporting option. Existing Today/7/30/90-day options remain available.
- All-time totals/funnel use all stored records and historical statuses. The daily chart stays bounded to 90 days and is labelled accordingly; it does not claim to plot all history.
- Transactions follows every result page, surfaces data-service failures, searches defensively, and sorts newest first.
- The Transactions page displays its matching agreement count, provides Clear filters, includes draft/awaiting-recipient filters, and adapts controls/status badges to phone widths.
- Customer/account-specific visibility remains separate from the staff-wide aggregate: the admin includes agreements across testing accounts. Successful payment volume comes from successful payment records, not agreement principal.

## Deployment and checks

Testing backend reached UPDATE_COMPLETE; testing-admin hosting **job 12** succeeded and the served JavaScript hash matched the release artifact. Customer/main/feature hosting was unchanged. Email signup remains available; payment, US SMS and WhatsApp activation holds were preserved.

**221 backend tests** and **28 admin tests** passed. Backend type checking and the admin release build passed. Targeted analysis reported no errors/warnings, with two existing RadioListTile deprecation notices in transaction details; the release retained its existing Cupertino font warning.

The deployed read-only views were invoked using the configured staff identity's actual Cognito groups. The default Overview returned **six agreements / three profiles**; Transactions returned **six agreements**. Agreement IDs matched the pre-deployment set. These checks did not log in through the staff browser or inspect its current filters/cache. No customer records, credentials, balances, payments or account roles were created or modified by the data checks.

Refresh the testing admin to load job 12. Overview should show All time; Transactions should show Showing 6 agreements with no search/status filter. A deliberate seven-day filter still legitimately reports zero for these older records. Zero payment volume remains accurate while the payment table has no successful charges.
