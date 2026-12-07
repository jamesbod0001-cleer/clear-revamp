# Cloud cost controls — 14 November 2026

## Scope

Testing backend and testing admin only. All environments and all existing schedules are preserved at the owner's request. Account-level budgets, allocation tags and routine-log retention apply to the AWS account. No provider readiness flags, payment credentials or customer money records are changed.

## Admin overview

The Overview API now reads materialized DynamoDB aggregates with partition-key queries, rather than scanning Agreement, Transaction, User and StatusHistory on every refresh. Existing change streams maintain eight total shards and daily shards. Each entity has an optimistic revision and stream sequence: duplicate deliveries, older events and concurrent updates cannot double-count contributions. Deletes remove contributions and retain tombstones so a concurrent bootstrap cannot resurrect them.

A ten-second response cache is invalidated by a transactional version counter. The API rejects initialization or a changing snapshot instead of returning misleading zeros. The response includes its generation time, displayed by the dashboard. Live events trigger a one-second debounce; a sixty-second reconciliation timer covers missed notifications. Other views retain their responsive event debounce. This does not remove every scan from every admin search or staff AI context query.

Run `npx tsx scripts/backfill-overview.ts` once after deploying streams, with AWS_PROFILE, OVERVIEW_SOURCE_API_ID, OVERVIEW_PROJECTION_TABLE and OVERVIEW_AGGREGATE_TABLE set to the testing resources. It reads minimal historical fields once, merges prior status history, preserves newer stream contributions and marks the summary ready only after success. It is not scheduled. Tables are retained on stack deletion.

## Ava allowance

All three inference paths (support, drafting/staff agents and dispute copilot) share one atomic testing allowance: USD 5 per UTC day. Existing per-account limits remain. Each inference reserves a conservative upper bound before calling Bedrock. Timeouts and metering failures keep the reservation; SDK automatic retries are disabled. Unknown model prices and missing production configuration fail closed. Token counts and estimated cost are retained for 90 days without prompt/customer text.

Simple requests use EU Claude Haiku 4.5; sensitive payment, identity, risk and dispute requests use EU Sonnet 4.6. Policy rates are conservative (micro-USD per token: Haiku 2 input/10 output; Sonnet 6 input/30 output), not invoice measurements. Text size and output limits bound reservations. This is a testing application allowance, **not an AWS account-wide hard spending limit**; other environments remain unchanged. Recheck [AWS Bedrock pricing](https://aws.amazon.com/bedrock/pricing/) before changing models. Exhaustion leaves manual/human support available.

## Logs

`python3 scripts/apply-cost-controls.py` previews the account plan; `--apply` applies it. Only confidently classified routine deployment/invalidation groups without an existing retention policy receive 30-day retention. Existing finite retention is never shortened. Financial, authentication, identity, dispute, support/audit and unclassified groups keep their current retention pending a confirmed record-retention policy. No log groups are deleted. Re-run the preview after deployments to identify newly created routine groups.

## Budget coverage

Environment and Project allocation tags are activated. The existing staging budget is preserved. A USD 300 monthly account-wide COST budget has no tag filter, with actual alerts at 25%, 50%, 80% and 100%, plus forecast at 100%, using the existing budget email subscriber. AWS budget alerts do not stop resources or spending; billing/tag attribution can lag and activation does not automatically correct all historical attribution.

## Environment candidates — report only

`develop` and `amplify-cleer-oluwajomilo` are candidates for a separate ownership/data/dependency review, not confirmed unused. Their schedules remain enabled. Main and feature payment jobs remain intact. `cleerx-staging` has database, ECS, cache, load balancer and NAT resources and recorded 54,382 requests over the reviewed seven days, so it must not be treated as idle. The Flutterwave NAT is a main payout dependency. No retirement or schedule disabling was performed.

## Validation

Backend type checks and 316 backend tests pass (144 shared, 172 handler). All 30 admin tests pass. Admin analysis has existing deprecation notices; no errors. New tests cover replay, cache invalidation, deletion, historical merge, usage accounting and allowance preservation after ambiguous inference failures.

## Deployment record

The final testing backend deployment completed successfully and wrote `amplify_outputs.json`; the root stack is `UPDATE_COMPLETE`. A live validation caught and corrected a DynamoDB reserved-keyword issue before the admin frontend was published. The correction aliases the bucket key and has a regression guard.

The one-time bootstrap processed 18 agreements, 0 transactions, 8 users, 0 disputes, 0 identity-verification rows and 3 exceptions. A later invocation of the deployed admin Overview handler matched the then-current source records: **19 agreements, 8 users, ₦73,030 agreement value, 0 successful payment records and ₦0 funded agreement value**. The increased agreement count was reflected by the stream rollup. A second invocation reused the cached generation timestamp. This validates the deployed handler and database access; it is not a browser login test or a bank reconciliation.

Testing-admin hosting job **17** succeeded. The published JavaScript hash matches the validated build, and the site returned HTTP 200. Other hosting branches remained unchanged.

Verified account settings: Environment and Project tags Active; account-wide USD 300 budget without CostFilters and five notifications; 75 routine EU West 1 log groups at 30 days. The other 918 existing groups retain their prior settings. All **14 enabled schedules** remain enabled.

The three AI entrypoints have the same allowance table and USD 5 daily ceiling. Live DynamoDB reservation and zero-usage settlement succeeded using a local no-inference stub, recorded as `DIAGNOSTIC_NO_INFERENCE`. No paid model inference was sent, so provider/model availability and actual model responses were not smoke-tested in this release.
