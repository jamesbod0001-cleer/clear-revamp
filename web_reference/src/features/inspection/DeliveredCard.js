import { html, useEffect, useState } from '../../lib/ui.js';
import { deliveredCardModel } from './model.js';

const CHECKS = ['Matches the listing (model, colour, size)', 'Powers on and works as described', 'No damage, missing parts or swaps'];

/** Delivered-item card with buyer urgency. Props: agreement, onRelease, onReport, tz */
export function DeliveredCard({ agreement: a, onRelease, onReport, tz }) {
  const [now, setNow] = useState(Date.now());
  const [done, setDone] = useState({});
  useEffect(() => { const t = setInterval(() => setNow(Date.now()), 1000); return () => clearInterval(t); }, []);
  const m = deliveredCardModel({ now, releaseEligibleAt: a.releaseEligibleAt, windowMs: a.windowMs, paused: a.paused, amount: a.amount, seller: a.sellerFirst, item: a.item, tz });
  const c = m.colors, n = CHECKS.filter((_, i) => done[i]).length;

  return html`
    <section class="card urg" style=${{ background: c.bg, borderColor: c.bd }}>
      <div class="urg-head">
        <span class="urg-ico" style=${{ background: c.accent }}><i class=${'ph-fill ' + m.icon}></i></span>
        <div>
          <div class="eyebrow" style=${{ color: c.accent }}>${m.eyebrow}</div>
          <div class="urg-title" style=${{ color: c.fg }}>${m.title}</div>
          <p class="urg-body" style=${{ color: c.sub }}>${m.body}</p>
        </div>
      </div>
      <div class="panel">
        <div class="row end">
          <div class="grow">
            <div class="muted s12">Report a problem by</div>
            <div class="s17 w600">${m.deadline}</div>
            ${m.local && html`<div class="muted s12">${m.local}</div>`}
          </div>
          <span class="mono s15 w600" style=${{ color: c.accent }}>${m.clock}</span>
        </div>
        <div class="bar"><div style=${{ width: m.pct + '%', background: c.bar }}></div></div>
        <div class="row wrap gap6">
          <i class="ph-bold ph-bell-ringing muted s13"></i><span class="muted s11">Reminders</span>
          ${m.reminders.map(r => html`<span class=${'rem ' + (r.sent ? 'sent' : '')}><i class=${'ph-bold ' + (r.sent ? 'ph-check' : 'ph-clock')}></i>${r.label}</span>`)}
        </div>
      </div>
      <div class="panel flush">
        <div class="row pad"><span class="grow s13 w600">Quick check before you release</span>
          <span class=${'s12 w600 ' + (n === CHECKS.length ? 'ok' : 'muted')}>${n === CHECKS.length ? 'All good ✓' : `${n} of ${CHECKS.length}`}</span></div>
        ${CHECKS.map((t, i) => html`
          <button class="check" onClick=${() => setDone(d => ({ ...d, [i]: !d[i] }))}>
            <i class=${done[i] ? 'ph-fill ph-check-square ok' : 'ph ph-square faint'}></i><span>${t}</span>
          </button>`)}
      </div>
      <div class="btns">
        <button class=${'btn ' + (m.urgent ? 'btn-white' : 'btn-mint')} disabled=${m.closed} onClick=${onRelease}>Release funds</button>
        <button class=${'btn ' + (m.urgent ? 'btn-red' : 'btn-outline')} disabled=${m.closed} onClick=${onReport}>Report issue</button>
      </div>
      <p class="foot" style=${{ color: c.sub }}>${m.foot}</p>
    </section>`;
}
