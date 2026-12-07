import { html } from '../lib/ui.js';
import { PerishableToggle } from '../features/create/PerishableToggle.js';
import { inspectionWindowMs, gatewayFee } from '../rules.js';
import { naira } from '../lib/format.js';
import { store, toast } from '../main.js';

const METHODS = [['COURIER', 'Courier'], ['RIDER', 'Own rider'], ['BUS', 'Bus park'], ['MEETUP', 'In person']];

export function CreateGoods({ s }) {
  const d = s.draft, set = p => store.set(st => ({ draft: { ...st.draft, ...p } }));
  const w = inspectionWindowMs({ ...d, sellerLevel: 'SILVER' });
  const windowText = w === 0 ? 'Funds release the moment the buyer gives the handover code. They check it first.' : `Buyer has ${w / 3_600_000} hours after delivery to report a problem.`;
  return html`
    <div class="scroll">
      <div class="h28">Who & what</div>
      <label class="card" style=${{ padding: '12px 14px', display: 'flex', flexDirection: 'column', gap: '4px' }}>
        <span class="s12 muted">Item</span>
        <input value=${d.item} onInput=${e => set({ item: e.target.value })} style=${{ border: 0, outline: 0, font: '600 16px Rethink Sans', background: 'transparent' }} />
      </label>
      <div><div class="s13 w600" style=${{ marginBottom: '6px' }}>Delivery</div>
        <div class="chips">${METHODS.map(([k, l]) => html`<button class=${'chip ' + (d.deliveryMethod === k ? 'on' : '')} onClick=${() => set({ deliveryMethod: k })}>${l}</button>`)}</div></div>
      <${PerishableToggle} value=${d.isPerishable} onChange=${v => set({ isPerishable: v })} />
      <div class="card" style=${{ padding: '12px 14px', display: 'flex', gap: '10px', alignItems: 'flex-start', background: '#EBF1FC', borderColor: '#C2CBDE' }}>
        <i class="ph-fill ph-timer" style=${{ color: '#1D3B75', fontSize: '18px' }}></i>
        <span class="s13" style=${{ color: '#1D3B75', lineHeight: 1.45 }}>${windowText}</span>
      </div>
      <div class="card">
        <div class="kv"><span>Amount</span><span>${naira(d.amount)}</span></div>
        <div class="kv"><span>Gateway fee (2%)</span><span>${naira(gatewayFee(d.amount))}</span></div>
        <div class="kv"><span>Cleer service fee</span><span>₦0 · free for now</span></div>
      </div>
      <div style=${{ flex: 1 }}></div>
      <button class="btn btn-mint btn-lg" onClick=${() => toast('Saved · next: review & fee split')}>Continue</button>
    </div>`;
}
