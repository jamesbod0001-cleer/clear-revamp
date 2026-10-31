import { html } from '../../lib/ui.js';

export function PerishableToggle({ value, onChange }) {
  return html`
    <button class="card tile" onClick=${() => onChange(!value)} aria-pressed=${value}>
      <span class="tile-ico warn"><i class="ph-bold ph-orange-slice"></i></span>
      <span class="grow left">
        <span class="s14 w600 block">Perishable item</span>
        <span class="muted s12 block">Food, cakes, flowers or fresh produce. The buyer gets 2 hours to report a problem instead of 24.</span>
      </span>
      <span class=${'switch ' + (value ? 'on' : '')}><span></span></span>
    </button>`;
}
