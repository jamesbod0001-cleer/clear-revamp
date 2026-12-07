import { html, useState } from '../lib/ui.js';
import { CountryPicker, BankPicker } from '../features/pickers/Pickers.js';
import { byIso } from '../data/countries.js';
import { RULES } from '../rules.js';
import { toast } from '../main.js';

const H1 = { fontSize: '28px', fontWeight: 600, letterSpacing: '-.02em', lineHeight: 1.15 };
const input = { height: '52px', borderRadius: '10px', background: 'var(--fill)', border: '1px solid var(--line2)', padding: '0 14px', font: '500 16px Rethink Sans', outline: 'none', width: '100%', minWidth: 0 };

/** F4 · abroad sign-up: details → codes → (ID) → ₦50 bank check → Face ID. Backed by growthAction bankCheckStart/Status in production. */
export function AbroadSignup() {
  const [step, setStep] = useState(1);
  const [d, setD] = useState({ iso: 'GB', phone: '', email: '', ch: 'wa', otp: '', bank: null, check: 'idle', demo: 'ok', faceId: false });
  const set = p => setD(x => ({ ...x, ...p }));
  const c = byIso(d.iso);
  const ok1 = d.phone.replace(/\D/g, '').length >= 6 && /\S+@\S+\.\S+/.test(d.email);
  const bar = html`<div class="row" style=${{ gap: '4px' }}>${[1, 2, 3, 4, 5, 6].map(i => html`<span style=${{ flex: 1, height: '4px', borderRadius: '4px', background: i <= step ? 'var(--navy)' : 'var(--line2)' }}></span>`)}</div>`;
  const cta = (label, on, go) => html`<button class="btn btn-mint btn-lg" disabled=${!on} onClick=${go}>${label}</button>`;
  const sendCheck = () => { set({ check: 'checking' }); setTimeout(() => set({ check: d.demo === 'ok' ? 'ok' : 'bad' }), 1500); };

  return html`<div class="scroll">
    <div class="row"><span class="grow"></span><span class="s13 muted">Step ${step} of 6</span></div>${bar}
    ${step === 1 && html`
      <div style=${H1}>Signing up from abroad</div>
      <p class="muted s14" style=${{ margin: 0, lineHeight: 1.5 }}>No Nigerian number needed. Your NIN or BVN and a Nigerian bank account in your name prove it’s you.</p>
      <div class="s13 w600">Where do you live now?</div>
      <${CountryPicker} iso=${d.iso} onChange=${iso => set({ iso })} />
      <div class="s13 w600">Your phone number</div>
      <div class="row"><span class="card" style=${{ height: '52px', padding: '0 12px', display: 'flex', alignItems: 'center' }}>${c[2]}</span>
        <input style=${input} inputmode="tel" placeholder="7700 900123" value=${d.phone} onInput=${e => set({ phone: e.target.value.replace(/\D/g, '').slice(0, 12) })} /></div>
      <div class="s12 muted">For WhatsApp codes and alerts. We never send SMS abroad.</div>
      <div class="s13 w600">Email</div>
      <input style=${input} inputmode="email" placeholder="you@example.com" value=${d.email} onInput=${e => set({ email: e.target.value.trim() })} />
      <div style=${{ flex: 1 }}></div>
      ${cta('Continue', ok1, () => setStep(2))}`}
    ${step === 2 && html`
      <div style=${H1}>Where should codes go?</div>
      ${[['wa', 'WhatsApp', `To ${c[2]} ${d.phone}`, 'ph-whatsapp-logo'], ['email', 'Email', `To ${d.email}`, 'ph-envelope-simple']].map(([k, t, s, ic]) => html`
        <button class="card tile" style=${{ borderColor: d.ch === k ? 'var(--navy)' : 'var(--line2)', borderWidth: '1.5px' }} onClick=${() => set({ ch: k })}>
          <i class=${'ph-fill ' + ic} style=${{ fontSize: '24px', color: k === 'wa' ? 'var(--ok)' : 'var(--link)' }}></i>
          <span class="grow left"><span class="s15 w600 block">${t}</span><span class="s12 muted block">${s}</span></span>
          <i class=${d.ch === k ? 'ph-fill ph-radio-button' : 'ph ph-circle'} style=${{ fontSize: '22px', color: 'var(--navy)' }}></i></button>`)}
      <input style=${{ ...input, letterSpacing: '.3em', textAlign: 'center' }} inputmode="numeric" placeholder="6-digit code" value=${d.otp} onInput=${e => set({ otp: e.target.value.replace(/\D/g, '').slice(0, 6) })} />
      <button class="chip" style=${{ alignSelf: 'center' }} onClick=${() => set({ otp: '731204' })}>Autofill 731204</button>
      <div style=${{ flex: 1 }}></div>
      ${cta('Verify code', d.otp.length === 6, () => setStep(3))}`}
    ${step === 3 && html`
      <div style=${H1}>Verify with NIN or BVN</div>
      <p class="muted s14" style=${{ margin: 0 }}>Same step as at home (see the Flutter VerifyIdentityScreen). Skipped in this reference.</p>
      <div style=${{ flex: 1 }}></div>
      ${cta('Continue', true, () => setStep(4))}`}
    ${step === 4 && html`
      <div style=${H1}>Prove your Nigerian bank</div>
      <p class="muted s14" style=${{ margin: 0, lineHeight: 1.5 }}>Send ₦${RULES.diaspora.bankCheckAmount} from an account in your name. We match it to your verified name and refund it straight away.</p>
      <${BankPicker} bank=${d.bank} onChange=${bank => set({ bank, check: 'idle' })} />
      ${d.bank && html`<div class="card">${[['Send', '₦50'], ['To account', '9900 482 913'], ['Bank', 'Providus · Cleer Verify'], ['Narration', 'CLR-7Q4M']].map(([l, v]) => html`<div class="kv"><span>${l}</span><span class="w600">${v}</span></div>`)}</div>`}
      ${d.check === 'checking' && html`<div class="card" style=${{ padding: '12px', textAlign: 'center' }}>Looking for your ₦50…</div>`}
      ${d.check === 'ok' && html`<div class="card" style=${{ padding: '12px', background: '#EEFDF3', borderColor: '#BFF5D3', color: 'var(--ok)' }}><b>BAKARE TUNDE ADEWALE</b><br/><span class="s12">${d.bank} matches your verified name. It’s now your payout bank.</span></div>`}
      ${d.check === 'bad' && html`<div class="card" style=${{ padding: '12px', background: '#FBEEF2', borderColor: '#F0D5DA', color: 'var(--red)' }}><b>OKONKWO CHINEDU P.</b><br/><span class="s12">Not in your name, so we refunded it.</span> <button class="s12 w600" style=${{ color: 'var(--red)', textDecoration: 'underline' }} onClick=${() => set({ check: 'idle' })}>Try again</button></div>`}
      <div class="chips" style=${{ justifyContent: 'center' }}><span class="s11 faint">Demo:</span>${[['ok', 'Name matches'], ['bad', 'Different name']].map(([k, l]) => html`<button class=${'chip ' + (d.demo === k ? 'on' : '')} onClick=${() => set({ demo: k, check: 'idle' })}>${l}</button>`)}</div>
      <div style=${{ flex: 1 }}></div>
      ${d.check === 'ok' ? cta('Continue', true, () => setStep(5)) : cta(d.check === 'checking' ? 'Checking…' : 'I’ve sent ₦50', !!d.bank && d.check === 'idle', sendCheck)}`}
    ${step >= 5 && html`
      <div style=${H1}>Lock it to this phone</div>
      <button class="card tile" style=${{ borderColor: d.faceId ? '#BFF5D3' : 'var(--navy)', background: d.faceId ? '#EEFDF3' : '#fff', borderWidth: '1.5px' }} onClick=${() => { set({ faceId: true }); toast('Face ID set up · works anywhere'); }}>
        <i class="ph-bold ph-scan-smiley" style=${{ fontSize: '26px', color: 'var(--navy)' }}></i><span class="grow left"><span class="s15 w600 block">${d.faceId ? 'Face ID is on' : 'Set up Face ID'}</span><span class="s12 muted block">Needed before your first release</span></span></button>
      <div class="card">${[['₦1m account limit', 'Add CAC to raise it to ₦20m.'], ['24h hold on your first payout', 'The usual rule for any new payout bank.'], [`Log-ins from ${c[1]} are normal for you`, 'We won’t flag them.'], ['Deadlines in your time too', `Shown in ${c[3]} time next to Lagos time.`]].map(([t, s]) => html`<div class="kv" style=${{ flexDirection: 'column', gap: '2px' }}><b class="s14">${t}</b><span class="s12">${s}</span></div>`)}</div>
      <div style=${{ flex: 1 }}></div>
      ${cta('Continue', d.faceId, () => toast('Next: create password → welcome'))}`}
  </div>`;
}
