import { html, useEffect, useState } from '../lib/ui.js';
import { naira } from '../lib/format.js';
import { cancelOptions, actions } from '../features/cancel/model.js';
import { sim, simRun, simSheet } from '../features/cancel/sim.js';

// v7 · Agreement details as the CUSTOMER sees it (buyer or seller). Every card/button comes from the server's
// cancelOptions(); all rules, deadlines and refund maths live in the backend (amplify/functions/shared/cancel.ts).
// Mirrors apps/cleer_user/lib/ui/cancel/cancel_widgets.dart. Test controls live in the side panel, not here.
const TONES = { info: ['#EFF3FB', '#030551'], good: ['#EEFDF3', '#005833'], warn: ['#FDF0E1', '#7A5320'], bad: ['#FBEEF2', '#9F1B1D'] };
const STATUS = {
  AWAITING_RECIPIENT: ['Waiting for seller', 'info'], AWAITING_FUNDING: ['Waiting for payment', 'info'], IN_PROGRESS: ['In escrow', 'good'],
  READY_FOR_RELEASE: ['Delivered', 'good'], DISPUTED: ['In dispute', 'bad'], CANCELLED: ['Cancelled', 'bad'], REJECTED: ['Declined', 'bad'],
};
const REASONS = { buyer: ['I no longer need it', 'Found it elsewhere', 'Ordered by mistake'], seller: ['Out of stock', 'Can’t deliver to that area', 'Price changed'] };
export const lagos = ms => new Date(ms).toLocaleString('en-GB', { weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit', hour12: true, timeZone: 'Africa/Lagos' })
  .replace(',', '').replace(' at ', ', ').replace(/ (am|pm)$/i, (m, x) => x.toLowerCase());
const left = (to, now) => { const m = Math.round((to - now) / 60000); return m <= 0 ? 'now' : m >= 120 ? `${Math.round(m / 60)}h left` : `${m}m left`; };

function Card({ tone, icon, title, body, children }) {
  const [bg, fg] = TONES[tone];
  const kids = [].concat(children ?? []).filter(Boolean);
  return html`<div style=${{ background: bg, borderRadius: '14px', padding: '14px', display: 'flex', flexDirection: 'column', gap: '6px' }}>
    <div style=${{ display: 'flex', gap: '8px', alignItems: 'center', color: fg, fontWeight: 600 }}><i class=${'ph-bold ' + icon}></i>${title}</div>
    <div class="s13" style=${{ lineHeight: 1.45, whiteSpace: 'pre-line' }}>${body}</div>
    ${kids.length > 0 && html`<div class="btns" style=${{ gridTemplateColumns: kids.length > 1 ? '1fr 1fr' : '1fr', marginTop: '6px' }}>${kids}</div>`}
  </div>`;
}
const Btn = ({ kind = 'navy', onClick, children }) => html`<button class=${'btn btn-' + kind} onClick=${onClick}>${children}</button>`;

export function CancelRefund() {
  const [st, setSt] = useState(sim.get());
  useEffect(() => sim.subscribe(setSt), []);
  const { s, viewer, err, sheet } = st;
  const o = cancelOptions(s, viewer);
  const buyer = viewer === 'buyer';
  // Responding: buyer answers the seller's request (full refund); seller answers the buyer's (fee kept). Asking is the reverse.
  const replyPv = o.refundPreview[buyer ? 'SELLER_CANCEL' : 'MUTUAL'], askPv = o.refundPreview[buyer ? 'MUTUAL' : 'SELLER_CANCEL'];
  const mutual = replyPv, nodel = o.refundPreview.SELLER_NO_DELIVERY;
  const req = o.request;
  const ended = ['CANCELLED', 'REJECTED'].includes(s.status);
  const [label, tone] = STATUS[s.status] ?? [s.status, 'info'];
  const counterparty = buyer ? 'Chioma Okafor' : 'Tunde Bakare';

  const cards = [];
  if (!ended) {
    if (s.status === 'AWAITING_RECIPIENT') cards.push(buyer
      ? html`<${Card} tone="info" icon="ph-hourglass" title="Waiting for the seller to accept" body=${`You’ll pay once they accept. Nothing is charged until then. Expires ${lagos(s.acceptBy)}.`} />`
      : html`<${Card} tone="info" icon="ph-handshake" title="Accept to continue" body=${`The buyer pays after you accept. Don’t send anything until the money is in escrow. Expires ${lagos(s.acceptBy)}.`}>${[html`<${Btn} kind="mint" onClick=${() => simRun(actions.accept)}>Accept</${Btn}>`, html`<${Btn} kind="outline" onClick=${() => simSheet('decline')}>Decline</${Btn}>`]}</${Card}>`);
    if (s.status === 'AWAITING_FUNDING') cards.push(buyer
      ? html`<${Card} tone="good" icon="ph-check-circle" title="Seller accepted · pay to lock it in" body=${`Pay within 48 hours (${left(s.payBy, s.now)}). Your money stays in escrow until you confirm delivery.`}>${o.canPay && html`<${Btn} kind="mint" onClick=${() => simSheet('pay')}>Pay ${naira(s.toPay)}</${Btn}>`}</${Card}>`
      : html`<${Card} tone="info" icon="ph-hourglass" title="Waiting for the buyer to pay" body=${`They have until ${lagos(s.payBy)}. If they don’t pay it expires and nothing is charged.`} />`);
    if (req?.status === 'PENDING' && req.byMe) cards.push(html`<${Card} tone="warn" icon="ph-clock" title="You asked to cancel" body=${`Waiting for a reply (${left(req.respondBy, s.now)}). If they don’t answer, Cleer decides.`}><${Btn} kind="outline" onClick=${() => simRun(actions.withdraw, viewer)}>Withdraw request</${Btn}></${Card}>`);
    if (req?.status === 'PENDING' && !req.byMe) cards.push(html`<${Card} tone="bad" icon="ph-question" title="They want to cancel" body=${`“${req.reason}”\n${buyer ? `If you agree you get the full ${naira(mutual.refund)} back, including the payment fee.` : `If you agree the buyer gets ${naira(mutual.refund)} back and you receive nothing. They chose to cancel, so their payment fee isn’t refunded.`}${req.needsReview ? ' Cleer checks cancellations over ₦50,000 first.' : ''} Reply by ${lagos(req.respondBy)} or Cleer decides.`}>${[html`<${Btn} onClick=${() => simRun(actions.respond, viewer, true)}>Agree to cancel</${Btn}>`, html`<${Btn} kind="outline" onClick=${() => simRun(actions.respond, viewer, false)}>Decline</${Btn}>`]}</${Card}>`);
    if (req?.status === 'REVIEW') cards.push(html`<${Card} tone="info" icon="ph-shield-check" title="Cleer is checking this cancellation" body="Both of you agreed. Cancellations over ₦50,000 get a quick check, usually within 1 working day." />`);
    if (req?.status === 'DECLINED' && req.byMe) cards.push(html`<${Card} tone="warn" icon="ph-prohibit" title="Cancel request declined" body="The agreement continues. If something is wrong, report a problem and Cleer will decide." />`);
    if (req?.status === 'REVIEW_REJECTED') cards.push(html`<${Card} tone="warn" icon="ph-prohibit" title="Cancellation not approved" body="The agreement continues. Report a problem if something is wrong." />`);
    if (s.status === 'DISPUTED') cards.push(html`<${Card} tone="bad" icon="ph-gavel" title="Cleer will decide" body=${`There was no reply to the cancel request, so it’s now a dispute. Add your evidence by ${lagos(s.dispute.respondBy)}.`} />`);
    if (o.canNoDelivery) cards.push(html`<${Card} tone="bad" icon="ph-warning" title="Seller hasn’t delivered" body=${`Nothing was sent by the delivery date. Cancel now for a full refund of ${naira(nodel.refund)}, including the payment fee.`}><${Btn} onClick=${() => simSheet('nodelivery')}>Cancel & refund</${Btn}></${Card}>`);
    if (!buyer && s.noDeliveryNotified && !s.shipped && s.status === 'IN_PROGRESS') cards.push(html`<${Card} tone="bad" icon="ph-warning" title="Delivery overdue" body=${`The buyer can now cancel. If they do, the ${naira(s.fee)} payment fee comes out of your next payout. Sent it already? Add tracking now.`}><${Btn} onClick=${() => simRun(actions.ship)}>Add tracking</${Btn}></${Card}>`);
    if (!buyer && s.status === 'IN_PROGRESS' && !s.shipped && !s.noDeliveryNotified) cards.push(html`<${Card} tone="good" icon="ph-lock" title="Money is in escrow" body=${`Send the item by ${lagos(s.deliverBy)}. You’re paid after the buyer confirms delivery.`}><${Btn} kind="mint" onClick=${() => simRun(actions.ship)}>Book delivery</${Btn}></${Card}>`);
    if (buyer && s.status === 'IN_PROGRESS' && !s.shipped && !o.canNoDelivery) cards.push(html`<${Card} tone="good" icon="ph-lock" title="Your money is in escrow" body=${`The seller should send it by ${lagos(s.deliverBy)}. If nothing is sent, you can cancel for a full refund from ${lagos(o.noDeliveryFrom)}.`} />`);
    if (s.shipped && ['IN_PROGRESS', 'READY_FOR_RELEASE'].includes(s.status)) cards.push(html`<${Card} tone="info" icon="ph-truck" title=${s.status === 'READY_FOR_RELEASE' ? 'Delivered' : 'On its way'} body=${buyer ? 'Something wrong when it arrives? Tap Problem within 24 hours of delivery (2 hours for perishables).' : 'You’re paid once the buyer confirms, or automatically after the inspection window.'} />`);
  }
  if (ended) cards.push(s.refund
    ? html`<div class="card" style=${{ padding: '14px' }}>
        <div class="row"><b class="grow">${buyer ? 'Refund' : 'Buyer refunded'} ${naira(s.refund.refund)}</b>${s.refund.status === 'SUCCESSFUL' ? html`<span class="s12 w600" style=${{ color: '#005833' }}>Arrived</span>` : html`<span class="s12 muted">On its way</span>`}</div>
        <div class="row" style=${{ gap: '6px', margin: '10px 0' }}>${['Started', 'Sent', 'Arrived'].map((x, i) => html`<span class="s12" style=${{ color: i <= (s.refund.status === 'SUCCESSFUL' ? 2 : 1) ? '#005833' : '#9AA09A' }}><i class=${'ph-bold ' + (i <= (s.refund.status === 'SUCCESSFUL' ? 2 : 1) ? 'ph-check-circle' : 'ph-circle')}></i> ${x}</span>`)}</div>
        <div class="s12 muted">${buyer ? `${s.refund.label}. ${s.refund.feeKept ? `The ${naira(s.refund.feeKept)} payment fee isn’t refundable.` : 'Includes the payment fee.'} Back to the method you paid with: transfer, USSD or OPay within 24h; cards 3–7 working days.` : `${s.refund.label}. The buyer is refunded ${naira(s.refund.refund)}.${s.recovery ? ` The ${naira(s.recovery.amount)} payment fee will be taken from your next payout.` : ''}`}</div>
      </div>`
    : html`<${Card} tone="info" icon="ph-x-circle" title="Agreement cancelled" body="Nothing was charged." />`);

  const canCancelTop = !ended && (o.canCancelNow || o.canRequest);
  const onCancelTop = () => (o.canCancelNow ? simSheet(viewer === 'seller' && s.status === 'AWAITING_RECIPIENT' ? 'decline' : 'cancelnow') : simSheet('ask'));

  return html`<div class="scroll" style=${{ position: 'relative' }}>
    <div class="topbar">
      <button class="back"><i class="ph ph-arrow-left"></i></button><div class="grow"></div>
      ${canCancelTop && html`<button class="chip" style=${{ color: '#9F1B1D', borderColor: '#EED8D8', background: '#FBEEF2' }} onClick=${onCancelTop}><i class="ph ph-x"></i> ${o.canCancelNow ? (viewer === 'seller' && s.status === 'AWAITING_RECIPIENT' ? 'Decline' : 'Cancel') : 'Ask to cancel'}</button>`}
    </div>
    <div>
      <div class="h20">iPhone 13, 128GB</div>
      <div class="row" style=${{ gap: '8px', marginTop: '4px' }}><span class="s13 muted grow">${buyer ? 'From' : 'To'} ${counterparty} · #K7P2QX</span><span class="s12 w600" style=${{ color: TONES[tone][1], background: TONES[tone][0], borderRadius: '999px', padding: '3px 10px' }}>${label}</span></div>
      <div style=${{ fontSize: '28px', fontWeight: 600, marginTop: '8px' }}>${naira(s.amount)}</div>
    </div>
    ${err && html`<div class="s13" style=${{ color: '#9F1B1D', background: '#FBEEF2', borderRadius: '10px', padding: '10px 12px' }}>${err}</div>`}
    ${cards}
    ${o.mustDispute && html`<div class="s12 muted">It’s on its way, so cancelling now needs a dispute: tap Problem.</div>`}
    ${!ended && s.paid > 0 && html`<div class="btns" style=${{ gridTemplateColumns: '1fr 1fr' }}><button class="btn btn-outline"><i class="ph ph-chat-circle-dots"></i> Chat</button><button class="btn btn-outline"><i class="ph ph-warning-circle"></i> Problem</button></div>`}

    ${sheet && html`<${Sheet} sheet=${sheet} s=${s} o=${o} viewer=${viewer} mutual=${askPv} nodel=${nodel} />`}
  </div>`;
}

function Sheet({ sheet, s, o, viewer, mutual, nodel }) {
  const [reason, setReason] = useState(null);
  const buyer = viewer === 'buyer';
  const body = {
    pay: [`Pay ${naira(s.toPay)} into escrow`, `${naira(s.amount)} + ${naira(s.toPay - s.amount)} payment fee.\nThe ${naira(s.fee)} fee is charged by our payment processor and isn’t refundable if you cancel. If the seller doesn’t deliver or loses a dispute, you get it back.`, 'Pay now', () => simRun(actions.pay)],
    cancelnow: ['Cancel this agreement?', 'Nothing has been paid, so there’s nothing to refund.', 'Yes, cancel', () => simRun(actions.cancelNow, viewer)],
    decline: ['Decline this agreement?', 'The buyer is told straight away. Nothing has been paid.', 'Decline', () => simRun(actions.cancelNow, viewer)],
    nodelivery: ['Cancel for non-delivery?', `You get ${naira(nodel?.refund ?? 0)} back, including the payment fee, to the method you paid with: transfer, USSD or OPay within 24h; cards 3–7 working days.`, 'Cancel & refund', () => simRun(actions.noDelivery)],
  }[sheet];
  return html`<div style=${{ position: 'sticky', bottom: 0, marginTop: 'auto', background: '#fff', borderRadius: '18px 18px 0 0', boxShadow: '0 -8px 30px rgba(3,5,81,.12)', padding: '16px', display: 'flex', flexDirection: 'column', gap: '10px' }}>
    <div style=${{ width: '36px', height: '4px', borderRadius: '2px', background: '#E6E8EB', alignSelf: 'center' }}></div>
    ${sheet === 'ask' ? html`
      <b style=${{ fontSize: '18px' }}>Ask to cancel</b>
      <div class="s13 muted">The other side has 24 hours to agree. If they don’t reply, Cleer decides. Nothing is refunded until then.</div>
      <div style=${{ display: 'flex', flexWrap: 'wrap', gap: '6px' }}>${REASONS[viewer].map(r => html`<button class=${'chip' + (reason === r ? ' on' : '')} onClick=${() => setReason(r)}>${r}</button>`)}</div>
      ${mutual && html`<div class="s12" style=${{ background: '#F6F7F9', borderRadius: '10px', padding: '10px' }}>${buyer ? `If they agree, you get ${naira(mutual.refund)} back. You’re choosing to cancel, so the ${naira(mutual.feeKept)} payment fee isn’t refundable.` : `If they agree, the buyer gets the full ${naira(mutual.refund)} back, including the payment fee. The ${naira(mutual.recoverFromSeller)} fee comes out of your next payout.`}</div>`}
      <div class="btns" style=${{ gridTemplateColumns: '1fr 1fr' }}><${Btn} kind="outline" onClick=${() => simSheet(null)}>Not now</${Btn}><${Btn} onClick=${() => reason && simRun(actions.requestCancel, viewer, reason)}>Send request</${Btn}></div>`
    : html`
      <b style=${{ fontSize: '18px' }}>${body[0]}</b>
      <div class="s13 muted" style=${{ whiteSpace: 'pre-line', lineHeight: 1.45 }}>${body[1]}</div>
      <${Btn} kind=${sheet === 'pay' ? 'mint' : 'navy'} onClick=${body[3]}>${body[2]}</${Btn}>
      <button class="btn btn-outline" onClick=${() => simSheet(null)}>Not now</button>`}
  </div>`;
}
