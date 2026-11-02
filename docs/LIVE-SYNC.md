# Shared state and live updates

The database remains authoritative. Buyer, seller and admin screens receive scoped `LiveChange` invalidations, then query the same persisted records through their normal permissions. Events contain record IDs, kind, agreement scope and timestamps only; they contain no balances, messages, GPS, proof keys, phone numbers or document contents. Regular clients can read scoped events but cannot publish them. Admin event access does not grant access to the records behind the events.

A DynamoDB stream publisher covers agreements, milestones/history, deliveries/proof, disputes/evidence/messages, transaction/payout/refund state, customer activity/verification and operational queues. This catches conditional mutations and trusted IAM writes even when their GraphQL response selection does not contain a complete model. Publication retries use the source event ID and are idempotent. Event records expire after 24 hours through DynamoDB TTL; TTL deletion timing is asynchronous.

Customer views reconcile from the server on relevant events, subscription establishment and app resume. Reads are coalesced and serialized; a change arriving during a read schedules a fresh follow-up. Watched delivery/detail/chat/dispute/milestone screens also reconcile every 5 seconds, and account/list views every 10 seconds, while in the foreground. Polling stops for unobserved or background views. Errors in critical snapshot reads surface rather than being treated as successful updates. The existing model subscriptions remain as additional triggers.

Staff grant/status/policy changes refresh the effective staff session; device registration runs once per identity after MFA so session refresh cannot create a write/event loop. Role-claim changes may require signing in again.

Admin views refresh on committed change events and reconcile every 10 seconds while visible. Audited revealed details, signed-file URLs and AI/Copilot requests are excluded from automatic repetition. Revealed views show a notice; hiding details restores automatic updates.

The expiring rider-link page polls minimal delivery state every 5 seconds while visible. It reflects terminal/disputed changes, disables closed actions, and stops GPS sharing when hidden or closed. GPS remains opt-in and throttled. Reassignment and expiry invalidate the link. Rider status writes compare the current status and rider before committing, so late updates cannot overwrite a newer state or reassignment.

Snapshot reads paginate active agreements, delivery history, dispute records/evidence/messages and agreement chat. Delivery snapshots replace prior state, including clearing a removed shipment; events are not blindly appended to an obsolete local snapshot.

Local regression tests cover metadata scope/privacy, duplicate publication, failed publication, rider terminal/CAS behavior, concurrent refreshes, pause/resume/error recovery, both parties observing the same delivery changes, removed-shipment clearing and admin live-view updates. Real subscriptions and deployed artifacts are checked in testing before release. These checks do not certify live payment settlement, real courier reliability, continuous GPS availability, or every physical-device/network transition. A short delay from DynamoDB streams, network conditions or server processing remains possible; the rider page and fallback reconciliation are polling, not websocket subscriptions.

The Activity table keeps its existing stream image format. A read-only deployment resource resolves its active stream ARN so both notification dispatch and live invalidation bind to the current stream rather than a stale Amplify custom-table output.

## Testing deployment verification

On 1 November 2026, a synthetic DynamoDB Shipment insert triggered the deployed publisher and delivered the same change ID to separate buyer, seller and ADMIN websocket connections. Both participants could re-read the shipment. An unrelated authenticated user received no event and could not read it; a buyer could not call the live-event publication mutation. Temporary identities and records were removed after the check. No real messages or financial operations were used. Local suites passed: 112 backend, 54 customer, 16 admin and 3 shared refresh-controller tests, with zero analyzer errors in the affected apps/package.
