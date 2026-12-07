import { html, render, useEffect, useState } from './lib/ui.js';
import { createStore, SAMPLE_AGREEMENT } from './data/store.js';
import { inspectionWindowMs, RULES } from './rules.js';
import { deviceTz } from './lib/format.js';
import { AgreementDetails } from './screens/AgreementDetails.js';
import { CreateGoods } from './screens/CreateGoods.js';
import { AbroadSignup } from './screens/AbroadSignup.js';
import { Policies } from './screens/Policies.js';
import { TrustedLink } from './screens/TrustedLink.js';
import { Statements } from './screens/Statements.js';
import { CancelRefund } from './screens/CancelRefund.js';
import { CancelTestPanel } from './screens/CancelTestPanel.js';

const SCREENS = [
  ['details', 'Agreement · delivered (urgency card)'],
  ['create', 'Send funds · goods step (perishable)'],
  ['abroad', 'Sign up from abroad (country, codes, ₦50 check, Face ID)'],
  ['trusted', 'Trusted person’s SMS link'],
  ['policies', 'Terms & policies reader'],
  ['statements', 'Receipt & statement · View PDF / Download'],
  ['cancel', 'Agreement · cancel & refund (v7)'],
];

const startWindow = (ag, offsetLeftMs) => {
  const windowMs = inspectionWindowMs(ag);
  return { ...ag, windowMs, releaseEligibleAt: Date.now() + (offsetLeftMs ?? windowMs) };
};

export const store = createStore({
  screen: 'details', toast: null, tz: deviceTz(),
  agreement: startWindow(SAMPLE_AGREEMENT, 5 * 3_600_000 + 12 * 60_000),
  draft: { amount: 45000, item: 'Birthday cake', deliveryMethod: 'RIDER', isPerishable: true },
});

let toastTimer;
export const toast = msg => { clearTimeout(toastTimer); store.set({ toast: msg }); toastTimer = setTimeout(() => store.set({ toast: null }), 2200); };
export const jumpLeft = ms => store.set(s => ({ agreement: { ...s.agreement, paused: false, releaseEligibleAt: Date.now() + ms } }));
export const setAgreement = patch => store.set(s => ({ agreement: startWindow({ ...s.agreement, ...patch }) }));

function App() {
  const [s, setS] = useState(store.get());
  useEffect(() => store.subscribe(setS), []);
  return html`
    <div class="stage">
      <aside class="side">
        <h1>Cleer · web reference</h1>
        <p class="muted s13">Rules: ${RULES.inspection.standardMs / 3.6e6}h standard · ${RULES.inspection.perishableMs / 3.6e6}h perishable · instant in person. Limits ₦50k / ₦1m / ₦20m.</p>
        <div class="card" style=${{ display: 'flex', flexDirection: 'column', gap: '8px' }}>
          ${SCREENS.map(([k, l]) => html`<button class=${'chip ' + (s.screen === k ? 'on' : '')} onClick=${() => store.set({ screen: k })}>${l}</button>`)}
        </div>
        <div class="card"><div class="s12 muted">Time zone (abroad users see local time)</div>
          <div class="chips" style=${{ marginTop: '8px' }}>${['Africa/Lagos', 'Europe/London', 'America/New_York', 'Asia/Dubai'].map(tz =>
            html`<button class=${'chip ' + (s.tz === tz ? 'on' : '')} onClick=${() => store.set({ tz })}>${tz.split('/')[1].replace('_', ' ')}</button>`)}</div></div>
        ${s.screen === 'cancel' && html`<${CancelTestPanel} />`}
      </aside>
      <div class="phone"><div class="screen">
        ${s.screen === 'details' && html`<${AgreementDetails} s=${s} />`}
        ${s.screen === 'create' && html`<${CreateGoods} s=${s} />`}
        ${s.screen === 'abroad' && html`<${AbroadSignup} />`}
        ${s.screen === 'trusted' && html`<${TrustedLink} />`}
        ${s.screen === 'policies' && html`<${Policies} />`}
        ${s.screen === 'statements' && html`<${Statements} />`}
        ${s.screen === 'cancel' && html`<${CancelRefund} />`}
      </div></div>
    </div>
    ${s.toast && html`<div class="toast">${s.toast}</div>`}`;
}

render(html`<${App} />`, document.getElementById('app'));
