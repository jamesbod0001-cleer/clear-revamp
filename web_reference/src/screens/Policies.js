import { html, useState } from '../lib/ui.js';
import { POLICIES, POLICY_GROUPS } from '../data/policies.js';

/** F8 · Terms & policies list → plain-English reader. */
export function Policies() {
  const [doc, setDoc] = useState(null);
  if (doc) {
    const [title, , updated, minutes, secs] = POLICIES[doc];
    return html`<div class="scroll">
      <div class="topbar"><button class="back" onClick=${() => setDoc(null)}><i class="ph ph-arrow-left"></i></button><div><div class="h20">${title}</div><div class="s12 muted">Updated ${updated} · ${minutes} min read</div></div></div>
      <div class="card" style=${{ padding: '18px 16px', display: 'flex', flexDirection: 'column', gap: '18px' }}>
        ${secs.map(([h, p, items]) => html`<div style=${{ display: 'flex', flexDirection: 'column', gap: '6px' }}>
          <div class="s15 w600">${h}</div>
          ${p && html`<div class="s14" style=${{ lineHeight: 1.55, color: 'var(--body)' }}>${p}</div>`}
          ${(items || []).map(i => html`<div class="row" style=${{ alignItems: 'flex-start', gap: '10px' }}><span style=${{ width: '5px', height: '5px', borderRadius: '50%', background: 'var(--ok2)', marginTop: '9px', flex: 'none' }}></span><span class="s14" style=${{ lineHeight: 1.5, color: 'var(--body)' }}>${i}</span></div>`)}
        </div>`)}
      </div></div>`;
  }
  return html`<div class="scroll">
    <div class="topbar"><span class="back"><i class="ph ph-arrow-left"></i></span><div><div class="h20">Terms & policies</div><div class="s12 muted">Plain-English versions</div></div></div>
    ${POLICY_GROUPS.map(([head, keys]) => html`<div>
      <div class="eyebrow muted" style=${{ margin: '0 2px 8px' }}>${head}</div>
      <div class="card">${keys.map((k, i) => html`<button class="row" style=${{ width: '100%', padding: '12px 14px', borderTop: i ? '1px solid var(--div)' : 0, gap: '12px' }} onClick=${() => setDoc(k)}>
        <span class="tile-ico" style=${{ background: '#EBF1FC', color: 'var(--navy)' }}><i class="ph-bold ph-scroll"></i></span>
        <span class="grow left"><span class="s14 w600 block">${POLICIES[k][0]}</span><span class="s12 muted block">${POLICIES[k][1]}</span></span>
        <span class="s12 w600" style=${{ color: 'var(--link)' }}>Read</span></button>`)}</div></div>`)}
  </div>`;
}
