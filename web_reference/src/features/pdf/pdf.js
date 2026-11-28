// PDF receipts + statements for the web reference app (jsPDF via esm.sh, no build step).
// Core fonts have no ₦ glyph, so PDFs print "NGN 1,150,000". The Flutter app also uses NGN for consistent embedded-font rendering.
import { jsPDF } from 'https://esm.sh/jspdf@2.5.2';

const NAVY = [3, 5, 81], INK = [28, 33, 28], MUTED = [109, 113, 109], LINE = [230, 232, 235], OK = [0, 88, 51];
export const ngn = n => 'NGN ' + Math.abs(n || 0).toLocaleString('en-NG', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

function header(doc, title, sub) {
  doc.setFont('helvetica', 'bold').setFontSize(20).setTextColor(...NAVY).text('Cleer', 40, 56);
  doc.setFont('helvetica', 'normal').setFontSize(9).setTextColor(...MUTED).text('Escrow payments · cleerpayments.com', 40, 70);
  doc.setFont('helvetica', 'bold').setFontSize(14).setTextColor(...INK).text(title, 555, 56, { align: 'right' });
  doc.setFont('helvetica', 'normal').setFontSize(9).setTextColor(...MUTED).text(sub, 555, 70, { align: 'right' });
}
function footer(doc) {
  const n = doc.getNumberOfPages();
  for (let i = 1; i <= n; i++) {
    doc.setPage(i).setDrawColor(...LINE).line(40, 800, 555, 800);
    doc.setFontSize(8).setTextColor(...MUTED).text('Funds are held in escrow until released, refunded or decided by Cleer.', 40, 814);
    doc.text(`Page ${i} of ${n}`, 555, 814, { align: 'right' });
  }
}

/** r: { code, item, amount, total, direction, status, date, rows:[[label,value]] }, parties: { holder, other } */
export function receiptPdf(r, { holder, other }) {
  const doc = new jsPDF({ unit: 'pt', format: 'a4' });
  header(doc, 'Receipt', '#' + r.code);
  doc.setDrawColor(...LINE).roundedRect(40, 96, 515, 110, 8, 8);
  doc.setFont('helvetica', 'bold').setFontSize(9).setTextColor(...OK).text(r.status, 297, 122, { align: 'center' });
  doc.setFontSize(28).setTextColor(...INK).text(ngn(r.amount), 297, 160, { align: 'center' });
  doc.setFont('helvetica', 'normal').setFontSize(10).setTextColor(...MUTED)
    .text(`${r.direction === 'OUT' ? `${holder} paid ${other}` : `${other} paid ${holder}`} · ${r.date}`, 297, 182, { align: 'center' });
  let y = 236;
  for (const [l, v] of r.rows) {
    doc.setFontSize(10).setTextColor(...MUTED).text(l, 40, y);
    doc.setTextColor(...INK).text(String(v).replace(/₦/g, 'NGN '), 555, y, { align: 'right' });
    doc.setDrawColor(240, 241, 243).line(40, y + 9, 555, y + 9);
    y += 26;
  }
  doc.setFont('helvetica', 'bold').setFontSize(12).setTextColor(...INK).text('Total', 40, y + 10).text(ngn(r.total), 555, y + 10, { align: 'right' });
  doc.setFillColor(246, 247, 249).rect(40, y + 26, 515, 26, 'F');
  doc.setFont('helvetica', 'normal').setFontSize(9).setTextColor(...MUTED).text('Cleer escrow reference', 50, y + 43);
  doc.setFont('courier', 'bold').setTextColor(54, 82, 135).text('#' + r.code, 545, y + 43, { align: 'right' });
  footer(doc);
  return doc;
}

/** s: { month, moneyIn, moneyOut, fees, rows:[{ date, title, note, fee, amount }] } */
export function statementPdf(s, { holder, monthLabel }) {
  const doc = new jsPDF({ unit: 'pt', format: 'a4' });
  header(doc, 'Statement · ' + monthLabel, holder);
  [['Money in', s.moneyIn, OK], ['Money out', s.moneyOut, INK], ['Fees paid', s.fees, MUTED]].forEach(([l, v, c], i) => {
    const x = 40 + i * 175;
    doc.setDrawColor(...LINE).roundedRect(x, 96, 165, 50, 6, 6);
    doc.setFont('helvetica', 'normal').setFontSize(9).setTextColor(...MUTED).text(l, x + 10, 114);
    doc.setFont('helvetica', 'bold').setFontSize(13).setTextColor(...c).text(ngn(v), x + 10, 134);
  });
  let y = 172;
  const head = () => {
    doc.setFillColor(...NAVY).rect(40, y, 515, 22, 'F');
    doc.setFont('helvetica', 'bold').setFontSize(9).setTextColor(255, 255, 255);
    doc.text('Date', 48, y + 15).text('Description', 110, y + 15).text('Fee', 470, y + 15, { align: 'right' }).text('Amount', 547, y + 15, { align: 'right' });
    y += 22;
  };
  head();
  if (!s.rows.length) { doc.setFont('helvetica', 'normal').setTextColor(...MUTED).text('No money moved this month.', 297, y + 30, { align: 'center' }); }
  for (const r of s.rows) {
    if (y > 760) { doc.addPage(); y = 96; head(); }
    doc.setFont('helvetica', 'normal').setFontSize(9).setTextColor(...INK);
    doc.text(r.date, 48, y + 15).text(r.title, 110, y + 15);
    if (r.note) doc.setTextColor(...MUTED).setFontSize(8).text(r.note, 110, y + 27);
    doc.setFontSize(9).setTextColor(...INK).text(r.fee ? ngn(r.fee) : '', 470, y + 15, { align: 'right' });
    doc.setTextColor(...(r.amount > 0 ? OK : INK)).text((r.amount > 0 ? '+' : '-') + ngn(r.amount), 547, y + 15, { align: 'right' });
    doc.setDrawColor(240, 241, 243).line(40, y + 34, 555, y + 34);
    y += 34;
  }
  footer(doc);
  return doc;
}

export const viewUrl = doc => URL.createObjectURL(doc.output('blob'));
export const download = (doc, filename) => doc.save(filename);
