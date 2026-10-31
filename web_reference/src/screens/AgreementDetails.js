import { html } from '../lib/ui.js';
import { DeliveredCard } from '../features/inspection/DeliveredCard.js';
import { naira } from '../lib/format.js';
import { toast, jumpLeft, setAgreement, store } from '../main.js';

const H = 3_600_000;

export function AgreementDetails({ s }) {
  const a = s.agreement;
  const jumps = a.windowMs <= 2 * H
    ? [['90m', 90 * 60_000], ['40m', 40 * 60_000], ['15m', 15 * 60_000], ['5s', 5000]]
    : [['20h', 20 * H], ['8h', 8.5 * H], ['2h', 2 * H], ['5s', 5000]];
  return html`
    <div class="scroll">
      <div class="topbar"><span class="back"><i class="ph ph-arrow-left"></i></span>
        <div><div class="h20">${a.item.split(',')[0]}</div><div class="muted s12">#${a.code} · from ${a.seller} · ${naira(a.amount)}</div></div></div>
      <${DeliveredCard} agreement=${a} tz=${s.tz}
        onRelease=${() => toast(`${naira(a.amount)} released to ${a.sellerFirst}`)}
        onReport=${() => { store.set(st => ({ agreement: { ...st.agreement, paused: true } })); toast('Reported · your money stays locked'); }} />
      <div class="card" style=${{ padding: '12px', display: 'flex', flexDirection: 'column', gap: '8px' }}>
        <div class="s12 muted">Prototype controls</div>
        <div class="chips">${jumps.map(([l, ms]) => html`<button class="chip" onClick=${() => jumpLeft(ms)}>${l} left</button>`)}
          <button class="chip" onClick=${() => store.set(st => ({ agreement: { ...st.agreement, paused: !st.agreement.paused } }))}>Toggle pause</button></div>
        <div class="chips">
          <button class=${'chip ' + (!a.isPerishable ? 'on' : '')} onClick=${() => setAgreement({ isPerishable: false })}>Standard</button>
          <button class=${'chip ' + (a.isPerishable ? 'on' : '')} onClick=${() => setAgreement({ isPerishable: true })}>Perishable</button>
          <button class=${'chip ' + (a.sellerLevel === 'GOLD' ? 'on' : '')} onClick=${() => setAgreement({ sellerLevel: a.sellerLevel === 'GOLD' ? 'SILVER' : 'GOLD' })}>Gold seller</button>
        </div>
        <div class="s12 muted">Window: ${a.windowMs / H}h · seller ${a.sellerLevel}</div>
      </div>
    </div>`;
}
