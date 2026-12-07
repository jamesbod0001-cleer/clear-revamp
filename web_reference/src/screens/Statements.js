import { html, useState } from '../lib/ui.js';
import { naira } from '../lib/format.js';
import { receiptPdf, statementPdf, viewUrl, download } from '../features/pdf/pdf.js';

// Sample data shaped like growthAction('receipt') / ('statement').
const RECEIPT = {
  code: 'K7P2QX', item: 'iPhone 15 Pro Max, 256GB', amount: 1150000, total: 1173000, direction: 'OUT', status: 'Delivered · awaiting release', date: '26 Oct 2026',
  rows: [['Item', 'iPhone 15 Pro Max, 256GB'], ['Seller', 'Chioma Okafor'], ['Amount', '₦1,150,000'], ['Gateway fee (2%)', '₦23,000 · paid by buyer'], ['Cleer service fee', '₦0 · free for now'], ['Paid with', 'Bank transfer'], ['Delivery', 'Courier'], ['Status', 'Delivered · awaiting release']],
};
const STATEMENT = {
  month: '2026-10', moneyIn: 164500, moneyOut: 1600500, fees: 32010,
  rows: [
    { date: '26 Oct', title: 'Paid into escrow', note: 'iPhone 15 Pro Max · #K7P2QX', fee: 23000, amount: -1150000 },
    { date: '25 Oct', title: 'Paid into escrow', note: 'Hair care bundle · #KA62H5', fee: 1250, amount: -62500 },
    { date: '15 Oct', title: 'Referral reward', note: 'to your payout bank', fee: 0, amount: 1000 },
    { date: '12 Oct', title: 'Paid into escrow', note: 'Ankara fabric · #ANK48F', fee: 960, amount: -48000 },
    { date: '4 Oct', title: 'Paid into escrow', note: 'Website & logo design · #E0B4MS', fee: 6800, amount: -340000 },
    { date: '3 Oct', title: 'Released to you', note: 'iPhone 14 · to GTBank ••4821', fee: 0, amount: 163500 },
  ],
};
const PARTIES = { holder: 'Tunde Bakare', other: 'Chioma Okafor' };

function PdfButtons({ make, filename, onView }) {
  return html`<div class="btns" style=${{ gridTemplateColumns: '1fr 1fr' }}>
    <button class="btn btn-outline" style=${{ color: 'var(--navy)', borderColor: 'var(--navy)' }} onClick=${() => onView(viewUrl(make()))}><i class="ph-bold ph-file-pdf"></i> View PDF</button>
    <button class="btn btn-mint" onClick=${() => download(make(), filename)}><i class="ph-bold ph-download-simple"></i> Download</button></div>`;
}

export function Statements() {
  const [tab, setTab] = useState('receipt');
  const [url, setUrl] = useState(null);
  if (url) return html`<div class="scroll" style=${{ padding: '56px 0 0' }}>
    <div class="topbar" style=${{ padding: '0 16px 8px' }}><button class="back" onClick=${() => { URL.revokeObjectURL(url); setUrl(null); }}><i class="ph ph-x"></i></button><div class="h20 grow">PDF</div>
      <a class="btn btn-mint" style=${{ height: '36px', textDecoration: 'none' }} href=${url} download=${tab === 'receipt' ? 'cleer-receipt-K7P2QX.pdf' : 'cleer-statement-2026-10.pdf'}>Download</a></div>
    <iframe src=${url} title="PDF preview" style=${{ flex: 1, border: 0, width: '100%', background: '#E4E7EC' }}></iframe></div>`;
  return html`<div class="scroll">
    <div class="seg">${[['receipt', 'Receipt'], ['statement', 'Statement']].map(([k, l]) => html`<button class=${tab === k ? 'on' : ''} onClick=${() => setTab(k)}>${l}</button>`)}</div>
    ${tab === 'receipt' ? html`
      <div class="card" style=${{ overflow: 'hidden' }}>
        <div style=${{ padding: '20px 16px 16px', textAlign: 'center' }}><div class="s12 w600" style=${{ color: '#0144CD' }}>${RECEIPT.status}</div>
          <div style=${{ fontSize: '32px', fontWeight: 600 }}>${naira(RECEIPT.amount)}</div><div class="s13 muted">You paid Chioma Okafor · ${RECEIPT.date}</div></div>
        ${RECEIPT.rows.map(([l, v]) => html`<div class="kv"><span>${l}</span><span>${v}</span></div>`)}
        <div class="kv"><b>Total</b><b>${naira(RECEIPT.total)}</b></div>
      </div>
      <${PdfButtons} make=${() => receiptPdf(RECEIPT, PARTIES)} filename="cleer-receipt-K7P2QX.pdf" onView=${setUrl} />`
    : html`
      <div class="row">${[['Money in', STATEMENT.moneyIn, 'var(--ok)'], ['Money out', STATEMENT.moneyOut, 'var(--ink)'], ['Fees paid', STATEMENT.fees, 'var(--muted)']].map(([l, v, c]) => html`
        <div class="card grow" style=${{ padding: '10px 12px' }}><div class="s11 muted">${l}</div><div class="s14 w600" style=${{ color: c }}>${naira(v)}</div></div>`)}</div>
      <div class="card">${STATEMENT.rows.map(r => html`<div class="kv"><span style=${{ width: '44px' }}>${r.date}</span><span class="grow"><b class="s13">${r.title}</b><br/><span class="s12 muted">${r.note}</span></span><span class=${r.amount > 0 ? 'ok w600' : 'w600'}>${r.amount > 0 ? '+' : '−'}${naira(Math.abs(r.amount))}</span></div>`)}</div>
      <${PdfButtons} make=${() => statementPdf(STATEMENT, { holder: PARTIES.holder, monthLabel: 'October 2026' })} filename="cleer-statement-2026-10.pdf" onView=${setUrl} />`}
  </div>`;
}
