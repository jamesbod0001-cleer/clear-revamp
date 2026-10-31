import { html, useEffect, useState } from '../lib/ui.js';
import { naira } from '../lib/format.js';
import { actions, SCENARIOS, H, DAY } from '../features/cancel/model.js';
import { sim, simReset, simRun, simAdvance, simView } from '../features/cancel/sim.js';
import { RULES } from '../rules.js';
import { lagos } from './CancelRefund.js';

// Developer / back-office panel for the v7 cancel flow. NOT part of the customer app:
// it stands in for the backend (scheduled jobs, webhooks), the admin console and the ledger.
export function CancelTestPanel() {
  const [st, setSt] = useState(sim.get());
  useEffect(() => sim.subscribe(setSt), []);
  const { cfg, s, viewer } = st;
  const chip = (on, label, onClick) => html`<button class=${'chip' + (on ? ' on' : '')} onClick=${onClick}>${label}</button>`;
  const row = children => html`<div style=${{ display: 'flex', flexWrap: 'wrap', gap: '6px' }}>${children}</div>`;
  const C = RULES.cancellation;

  return html`<div class="card" style=${{ display: 'flex', flexDirection: 'column', gap: '10px', borderColor: '#F3D9A6', background: '#FFFBF3' }}>
    <div class="s11 w600" style=${{ color: '#7A5320', letterSpacing: '.06em', textTransform: 'uppercase' }}>Test controls · not in the app</div>

    <div class="s12 muted">Start from</div>
    ${row(SCENARIOS.map(([k, l]) => chip(cfg.scenario === k, l, () => simReset({ scenario: k }))))}
    ${row([
      ...[40_000, 100_000, 1_150_000].map(a => chip(cfg.amount === a, naira(a), () => simReset({ amount: a }))),
      ...[['SENDER', 'Buyer pays fee'], ['SPLIT', '50/50'], ['RECIPIENT', 'Seller pays fee']].map(([k, l]) => chip(cfg.feeBearer === k, l, () => simReset({ feeBearer: k }))),
    ])}

    <div class="s12 muted">Phone shows</div>
    ${row([['buyer', 'Buyer’s app'], ['seller', 'Seller’s app']].map(([k, l]) => chip(viewer === k, l, () => simView(k))))}

    <div class="s12 muted">Clock (scheduled job runs on every step) · ${lagos(s.now)}</div>
    ${row([['+1h', H], ['+24h', 24 * H], ['+48h', 48 * H], ['+3d', 3 * DAY]].map(([l, ms]) => chip(false, l, () => simAdvance(ms))))}

    <div class="s12 muted">Outside events</div>
    ${row([
      s.shipped && s.status === 'IN_PROGRESS' && chip(false, 'Courier: delivered', () => simRun(actions.deliver)),
      s.refund?.status === 'PENDING' && chip(false, 'Flutterwave: refund arrived', () => simRun(actions.refundArrives)),
      s.recovery && chip(false, 'Seller’s next payout ₦50,000', () => simRun(actions.nextSellerPayout, 50_000)),
    ].filter(Boolean))}

    <div class="s12 muted">Cleer admin console</div>
    ${s.request?.status === 'REVIEW'
      ? html`<div class="s12">Review queue: ${s.request.by} asked “${s.request.reason}”, ${Math.round((s.request.at - s.fundedAt) / 60000)} min after paying.</div>
        ${row([chip(false, 'Approve & refund', () => simRun(actions.adminApprove)), chip(false, 'Reject', () => simRun(actions.adminReject))])}`
      : html`<div class="s12 muted">Nothing in the review queue.</div>`}
    ${['DISPUTED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(s.status) && s.paid > 0 && row([chip(false, 'Decide dispute for buyer', () => simRun(actions.disputeForBuyer))])}

    <div class="s12 muted">Ledger</div>
    <div class="s12" style=${{ display: 'grid', gridTemplateColumns: '1fr auto', gap: '2px 10px' }}>
      <span>Status</span><b>${s.status}${s.cancelReason ? ` · ${s.cancelReason}` : ''}</b>
      <span>Buyer paid</span><span>${naira(s.paid)}</span>
      <span>Refund</span><span>${s.refund ? `${naira(s.refund.refund)} · ${s.refund.status.toLowerCase()}` : '—'}</span>
      <span>Fee kept</span><span>${s.refund ? naira(s.refund.feeKept) : '—'}</span>
      <span>Fee recovery</span><span>${s.recovery ? `${naira(s.recovery.amount)} · ${s.recovery.status.toLowerCase()}` : '—'}</span>
      ${s.sellerPayout && html`<span>Next payout</span><span>${naira(s.sellerPayout.net)} (−${naira(s.sellerPayout.deduct)})</span>`}
    </div>

    <div class="s12 muted">Event log</div>
    <div style=${{ maxHeight: '180px', overflow: 'auto', display: 'flex', flexDirection: 'column', gap: '4px' }}>
      ${s.log.slice().reverse().map(e => html`<div class="s11"><span class="muted">${lagos(e.at)}</span> · <b>${e.who}</b> · ${e.text}</div>`)}
    </div>
    <div class="s11 muted">Accept ${C.acceptMs / H}h · pay ${C.payAfterAcceptMs / H}h · reply ${C.requestReplyMs / H}h · deliver ${C.defaultDeliveryDays}d + ${C.deliveryGraceMs / H}h · review over ${naira(C.reviewAbove)}</div>
  </div>`;
}
