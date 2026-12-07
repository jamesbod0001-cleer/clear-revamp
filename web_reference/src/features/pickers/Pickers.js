import { html, useState } from '../../lib/ui.js';
import { searchCountries, byIso, flag, POPULAR_COUNTRIES } from '../../data/countries.js';
import { searchBanks, BANKS, POPULAR_BANKS } from '../../data/banks.js';

function SearchList({ placeholder, search, row, onPick }) {
  const [q, setQ] = useState('');
  const hits = search(q);
  return html`
    <div class="card" style=${{ overflow: 'hidden', boxShadow: '0 8px 24px rgba(3,5,81,.08)' }}>
      <div class="row" style=${{ padding: '8px 10px', borderBottom: '1px solid var(--div)' }}>
        <i class="ph ph-magnifying-glass faint" style=${{ fontSize: '18px' }}></i>
        <input class="grow" style=${{ minWidth: 0, height: '36px', border: 0, outline: 0, font: '500 15px Rethink Sans', background: 'transparent' }} placeholder=${placeholder} value=${q} onInput=${e => setQ(e.target.value)} autofocus />
        <span class="s11 faint">${hits.length} found</span>
      </div>
      <div style=${{ maxHeight: '260px', overflowY: 'auto' }}>
        ${hits.length ? hits.map(h => html`<button class="row" style=${{ width: '100%', padding: '10px 12px', borderTop: '1px solid var(--div)' }} onClick=${() => onPick(h)}>${row(h)}</button>`)
          : html`<div class="muted s13" style=${{ padding: '16px', textAlign: 'center' }}>Nothing matches that</div>`}
      </div>
    </div>`;
}

function Field({ lead, title, sub, onClick, open }) {
  return html`<button class="row" onClick=${onClick} style=${{ width: '100%', height: '52px', borderRadius: '10px', background: '#fff', border: '1.5px solid var(--navy)', padding: '0 14px', gap: '10px' }}>
    ${lead}<span class="grow left"><span class="s15 w600 block" style=${{ whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>${title}</span>${sub && html`<span class="s11 muted block">${sub}</span>`}</span>
    <i class=${'ph-bold ' + (open ? 'ph-caret-up' : 'ph-caret-down')} style=${{ color: 'var(--link)' }}></i></button>`;
}

export function CountryPicker({ iso, onChange }) {
  const [open, setOpen] = useState(false);
  const c = byIso(iso);
  const pick = k => { onChange(k); setOpen(false); };
  return html`<div style=${{ display: 'flex', flexDirection: 'column', gap: '8px' }}>
    <${Field} lead=${html`<span style=${{ fontSize: '22px' }}>${flag(c[0])}</span>`} title=${c[1]} sub=${c[2]} open=${open} onClick=${() => setOpen(!open)} />
    ${open && html`<${SearchList} placeholder="Search country or code" search=${searchCountries} onPick=${x => pick(x[0])}
      row=${x => html`<span style=${{ fontSize: '20px' }}>${flag(x[0])}</span><span class="grow left s14">${x[1]}</span><span class="s13 muted">${x[2]}</span>`} />`}
    <div class="chips"><span class="s11 faint" style=${{ alignSelf: 'center' }}>Popular:</span>
      ${POPULAR_COUNTRIES.map(k => html`<button class=${'chip ' + (k === iso ? 'on' : '')} onClick=${() => pick(k)}>${flag(k)} ${({ GB: 'UK', US: 'USA', AE: 'UAE' })[k] || byIso(k)[1]}</button>`)}</div>
  </div>`;
}

export function BankPicker({ bank, onChange }) {
  const [open, setOpen] = useState(false);
  const cur = BANKS.find(b => b[0] === bank);
  const pick = k => { onChange(k); setOpen(false); };
  return html`<div style=${{ display: 'flex', flexDirection: 'column', gap: '8px' }}>
    <${Field} lead=${html`<i class="ph-bold ph-bank" style=${{ fontSize: '22px', color: 'var(--navy)' }}></i>`} title=${cur ? cur[1] : 'Choose your bank'} sub=${cur ? cur[2] : BANKS.length + ' Nigerian banks'} open=${open} onClick=${() => setOpen(!open)} />
    ${open && html`<${SearchList} placeholder="Search bank, e.g. Wema or microfinance" search=${searchBanks} onPick=${b => pick(b[0])}
      row=${b => html`<span class="grow left s14">${b[1]}</span><span class="s11 muted">${b[2]}</span>`} />`}
    <div class="chips"><span class="s11 faint" style=${{ alignSelf: 'center' }}>Popular:</span>
      ${POPULAR_BANKS.map(k => html`<button class=${'chip ' + (k === bank ? 'on' : '')} onClick=${() => pick(k)}>${k}</button>`)}</div>
  </div>`;
}
