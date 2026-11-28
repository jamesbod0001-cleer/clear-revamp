# Ava assistants and agents

Implemented locally, 12 November 2026. Ada's current product branding is now **Ava**. Historical AI sender labels are normalized on display; human staff names and customer names are preserved. No production records were migrated.

## Entry points

| Assistant | Where | Behavior |
| --- | --- | --- |
| Support | Existing help/chat and “Ask Ava about this” entry points | Explains Cleer policy, looks up only the caller's own account/agreements, suggests approved screens and hands off to human support. |
| Agreement drafting | Create agreement → Additional details → Draft with Ava | Generates proposed description/terms from the user's brief. The user must review and explicitly apply the draft. Only description changes; amounts, dates, bank details and acceptance rules remain under normal form/server validation. Both responsive form variants are connected. |
| Seller drafting | My storefront → Listing editor → Draft with Ava | Prepares a listing description from the user's details. It cannot publish a listing. A review checkbox and explicit apply action are required. |
| Dispute copilot | Admin → Disputes → Ava dispute copilot | Summarizes redacted evidence, highlights missing information and offers a non-executable recommendation. Partial snapshots, missing/invalid source references and oversized context require human review. |
| Operations | Admin → Overview → Ava operations assistant | Reviews a bounded snapshot of pending/failed payouts, refunds and unresolved exceptions. Requires `refund.issue` or `payout.retry`. No automatic background inference or money actions. |
| Risk | Admin → Risk & links → Ava risk assistant | Explains selected risk signals and suggests evidence checks. Requires `risk.manage`; it cannot freeze an account, approve identity or decide a dispute. |

## Server and data boundaries

- Existing `askSupportAgent` remains the chat endpoint. Replies include a server message ID so the client can reconcile the RPC response with subscription events without duplicating replies. Concurrent sends are guarded and disposed screens are not updated.
- New authenticated `askAvaAgent(agent, prompt)` accepts only `AGREEMENT` or `SELLER` for customer requests. It does not accept record IDs or arbitrary tools. Draft generation does not load other accounts or change application records.
- Staff assistants use `adminQuery` views `avaOperations`, `avaRisk` and the existing `disputeCopilot`. Active staff status, role permissions, overrides and staff security checks precede data access. Each staff inference requires a successful audit record before model invocation.
- Operational snapshots contain selected IDs, status, amounts, timestamps, exception kind/severity and sampling metadata. Names, bank details, identity documents and free-text exception descriptions are excluded. Partial samples are labelled and are not represented as reconciled bank balances.
- Support records are customer-readable by participant ownership. All message/thread writes and staff access go through checked backend actions. This prevents customers from writing forged AI replies and prevents direct broad staff-group reads of message content.
- `AvaRequest` provides backend-owned, unique daily request slots. A customer shares the 50-request UTC-day budget across support and drafting; staff share a separate 50-request budget across staff assistants. Concurrent slot claims cannot exceed the budget. Only hashed account/day keys and metering metadata are stored; TTL removes old slots after approximately two days.
- User input, legacy chat history and tool results are redacted before inference. Tool destinations are fixed and screen suggestions are allowlisted. The model has no generic network or money-movement tools.
- Model responses must meet the expected JSON shape. Invented source IDs, unsafe output, invalid/oversized drafts, refusal, malformed output and provider failure produce a labelled unavailable response with no applicable draft. Agreement drafts are capped at the existing 500-character description limit; seller drafts are capped at 2,000 characters.
- Support retains knowledge-based fallback and human handoff. New draft agents do not manufacture a completed draft when the model is unavailable.

## Human handover (in-app support)

Diagnosed on testing, 13 November 2026: Ava last ran on 1 November. One customer's chat had been handed to staff, a staff member replied once, and the thread stayed `HUMAN` without being resolved. Every later customer message went only to the staff queue, so the customer got no reply for 12 days. The model configuration (`eu.anthropic.claude-sonnet-4-6`) exists and is active; the model was not the cause.

Rules now (`amplify/functions/shared/support-routing.ts`):

- Staff own a chat only while actively replying: `support.reply` records `lastHumanReplyAt`, and for 30 minutes after it customer messages go to staff only.
- Otherwise Ava answers, including while waiting for a person. A requested handover stays in the staff queue (`WAITING_HUMAN`), and Ava is told a person will also reply and not to escalate again. An idle `HUMAN` chat returns to `WAITING_HUMAN` when Ava answers, so it reappears in the default queue. Older `HUMAN` threads without `lastHumanReplyAt` count as idle.
- A model failure with no knowledge-base answer gives an explicit "Ava is unavailable" reply and queues the chat for staff; the next message retries Ava.
- Ava's daily budget is consumed only when Ava answers. Over the limit (or if metering is unavailable) the message is queued for staff with a clear reply instead of an error.
- A resolved chat that receives a message reopens with Ava.
- The app sends every text message through `askSupportAgent`; the server decides who answers. Photos still go to staff via `supportSend`. Older installed builds keep sending to staff once a chat is handed over until they update.

## Configuration and rollout

The implementation reuses the existing AWS Bedrock SDK and IAM integration. Customer assistants use `SUPPORT_LLM_MODEL_ID`; staff assistants use the existing configured model environment. Region is selected by `SUPPORT_LLM_REGION` or the Lambda AWS region. Model credentials are never placed in Flutter.

Deploy the matching backend/schema before exposing the updated clients. The backend adds the private `AvaRequest` table/index/TTL and the `askAvaAgent` operation, and tightens support model authorization. The existing app uses checked growth/admin endpoints for those writes.

This work remains local. Main, Flutterwave, sandbox credentials and AWS deployments were not changed. Live Bedrock account/model availability and deployed GraphQL/subscription permissions still require controlled testing after an authorized deployment. In particular, unavailable model access must display the fallback instead of pretending AI is active.

## Verification

Local checks cover concurrent metering, cross-account/thread budgets, staff permission denials and overrides, audit-before-inference, selected snapshot fields, injection/input bounds, response/schema/source validation, unsafe output, support privacy and handoff, historical AI labels, duplicate-reply reconciliation, review-before-apply and explicit staff-only inference. Existing application and financial-rule tests are retained.

Final execution counts and build results are recorded in `APPLICATION-QUALITY-REVIEW.md`. Local model tests use isolated responses; they do not certify the accuracy of live-generated advice.
