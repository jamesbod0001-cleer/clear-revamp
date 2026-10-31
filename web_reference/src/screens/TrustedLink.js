import { html, useState } from '../lib/ui.js';
import { naira } from '../lib/format.js';

/** F6 · the trusted person's SMS-link page (/t/:token). Production: trustedLinkAction(token, view|check|revealCode|approve|report). */
const CHECKS = [['match', 'It’s the iPhone 15 Pro Max Tunde ordered'], ['works', 'It powers on and works'], ['damage', 'No damage, missing parts or swaps']];

export function TrustedLink() {
  const [chk, setChk] = useState({});
  const [code, setCode] = useState(null);
  const [step, setStep] = useState('check'); // check | report | ok | reported
  const [reason, setReason] = useState(null);
  const [photos, setPhotos] = useState(0);
  const [canRelease, setCanRelease] = useState(false);
  const n = Object.values(chk).filter(Boolean).length;
  const err = msg => alert(msg);
  return html`<div class="scroll">
    <div class="s12 w600 ok"><i class="ph-fill ph-seal-check"></i> Cleer · protected delivery</div>
    <div style=${{ fontSize: '24px', fontWeight: 600 }}>Hi Folasade</div>
    <p class="s14" style=${{ margin: 0, lineHeight: 1.5, color: 'var(--body)' }}>Tunde asked you to receive the iPhone 15 Pro Max from Chioma (${naira(1150000)}, held safely by Cleer). Check it, then give the rider the code.</p>
    <label class="row s12 muted"><input type="checkbox" checked=${canRelease} onChange=${e => setCanRelease(e.target.checked)} /> Demo: Tunde allowed me to release</label>
    ${step === 'check' && html`
      <div class="panel flush card">
        <div class="row pad"><span class="grow s14 w600">1 · Check it before you give the code</span><span class="s12 w600 muted">${n === 3 ? 'All good ✓' : n + ' of 3'}</span></div>
        ${CHECKS.map(([k, t]) => html`<button class="check" onClick=${() => setChk(c => ({ ...c, [k]: !c[k] }))}><i class=${chk[k] ? 'ph-fill ph-check-square ok' : 'ph ph-square faint'}></i><span>${t}</span></button>`)}
      </div>
      <div class="card" style=${{ background: 'var(--navy)', borderColor: 'var(--navy)', color: '#fff', padding: '16px', textAlign: 'center', display: 'flex', flexDirection: 'column', gap: '8px', alignItems: 'center' }}>
        <span class="s13" style=${{ color: '#C2CBDE' }}>2 · Handover code for the rider</span>
        <span class="mono" style=${{ fontSize: '32px', fontWeight: 600, letterSpacing: '.1em' }}>${code || '••••••'}</span>
        ${code ? html`<span class="s12" style=${{ color: '#C2CBDE' }}>Read it to the rider only once you have the item</span>`
          : html`<button class="btn btn-mint" style=${{ height: '36px' }} onClick=${() => n < 3 ? err('Tick all 3 checks before you show the code.') : setCode('482713')}>Show code</button>`}
      </div>
      <div class="btns" style=${{ gridTemplateColumns: '1fr 1fr' }}>
        <button class="btn btn-mint" onClick=${() => code ? setStep('ok') : err('Check it and show the code to the rider first.')}>It’s all fine</button>
        <button class="btn btn-outline" style=${{ color: 'var(--red)', borderColor: 'var(--red)' }} onClick=${() => setStep('report')}>Something’s wrong</button>
      </div>`}
    ${step === 'report' && html`<div class="card" style=${{ padding: '14px', display: 'flex', flexDirection: 'column', gap: '12px' }}>
      <div class="s15 w600">What’s wrong?</div>
      <div class="chips">${['Wrong item', 'Damaged', 'Missing parts', 'Doesn’t work'].map(r => html`<button class=${'chip ' + (reason === r ? 'on' : '')} onClick=${() => setReason(r)}>${r}</button>`)}</div>
      <button class="btn btn-outline" onClick=${() => setPhotos(p => Math.min(5, p + 1))}><i class="ph-bold ph-camera"></i> ${photos ? photos + ' photo' + (photos > 1 ? 's' : '') + ' added ✓' : 'Add photos'}</button>
      <div class="s12 muted">Don’t give the code. Keep the item or hand it back to the rider. The money stays locked.</div>
      <button class="btn btn-red" disabled=${!reason || !photos} onClick=${() => setStep('reported')}>Send report to Tunde</button>
      <button class="s13" onClick=${() => setStep('check')}>Back</button></div>`}
    ${(step === 'ok' || step === 'reported') && html`<div class="card" style=${{ padding: '18px', textAlign: 'center', background: step === 'ok' ? '#EEFDF3' : '#FBEEF2' }}>
      <i class=${'ph-fill ' + (step === 'ok' ? 'ph-check-circle ok' : 'ph-warning-circle')} style=${{ fontSize: '40px', color: step === 'ok' ? '' : 'var(--red)' }}></i>
      <div class="s17 w600">${step === 'reported' ? 'Report sent to Tunde' : canRelease ? 'Done · ₦1,150,000 released' : 'Thanks, Folasade!'}</div>
      <div class="s14" style=${{ color: 'var(--body)' }}>${step === 'reported' ? 'The money stays locked. Keep the item safe until you hear from Cleer.' : canRelease ? 'Chioma has been paid. Tunde got a receipt.' : 'We’ve told Tunde it arrived and looks right.'}</div></div>`}
    <div class="s11 faint" style=${{ textAlign: 'center' }}>Only for this delivery · link expires after handover</div>
  </div>`;
}
