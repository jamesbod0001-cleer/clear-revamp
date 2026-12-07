# Accepted agreement navigation and action lists

The details page and agreement cards sent every non-creator back into acceptance for both AWAITING_RECIPIENT and AWAITING_FUNDING. An accepted seller therefore returned to the acceptance flow when opening details. The homepage also treated both statuses as an invitee task, leaving the seller under Needs your action while the buyer owed payment.

A shared role-aware policy now distinguishes acceptance from funding. The invited participant responds while awaiting acceptance. Once awaiting funding, the buyer needs action and the seller awaits the other party. Accepted sellers open details directly; seller-created invitations retain their buyer checkout route. Unknown viewers are not classified as participants requiring action. Both the details page and cards use the same navigation decision.

Acceptance success invalidates ongoing agreements, the individual details read and cancellation/payment options so those screens fetch current server state immediately. The success copy says Agreement accepted while payment is outstanding. Waiting banners and reminder cards follow the party whose action is outstanding.

Validation: 142 customer tests passed, including new role/status tests and homepage provider tests alongside checkout regressions. A separate widget regression exercises the View Agreement button and route transition. Analyzer reports no errors; remaining warnings concern pre-existing unused private helpers. No backend records, payment flags, provider settings or ownership rules were changed.

Deployment: customer testing hosting job 42 succeeded. Served JavaScript SHA-256 matched the build; main and admin hosting remained unchanged. The additional View Agreement navigation test passed (143 total tests across the full suite and separate navigation check).
