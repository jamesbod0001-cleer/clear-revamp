import PDFDocument from 'pdfkit';
import type { Statement } from './statement';

/**
 * v6 · server-side statement PDF (same layout as the app's CleerPdf.statement).
 * Fonts are passed in as TTF buffers (amounts use the ISO NGN currency label). Passing `font` to the constructor also stops PDFKit
 * loading its built-in Helvetica AFM files, which esbuild doesn't bundle.
 */
const NAVY = '#030551', INK = '#1C211C', MUTED = '#6D716D', LINE = '#E6E8EB', DIV = '#F0F1F3', OK = '#005833';
const ngn = (n: number) => 'NGN ' + Math.abs(n || 0).toLocaleString('en-NG', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

export async function statementPdf(s: Statement, opts: { holder: string; monthLabel: string; fonts: { regular: Buffer; bold: Buffer } }): Promise<Buffer> {
  const doc = new PDFDocument({ size: 'A4', margin: 40, font: opts.fonts.regular as any, info: { Title: `Cleer statement ${opts.monthLabel}`, Author: 'Cleer' }, bufferPages: true });
  const chunks: Buffer[] = [];
  doc.on('data', c => chunks.push(c));
  const done = new Promise<Buffer>((resolve, reject) => { doc.on('end', () => resolve(Buffer.concat(chunks))); doc.on('error', reject); });
  doc.registerFont('R', opts.fonts.regular); doc.registerFont('B', opts.fonts.bold);
  const regular = 'R', bold = 'B';
  const money = ngn;

  const header = () => {
    doc.font(bold).fontSize(20).fillColor(NAVY).text('Cleer', 40, 40);
    doc.font(regular).fontSize(9).fillColor(MUTED).text('Escrow payments · cleerpayments.com', 40, 64);
    doc.font(bold).fontSize(14).fillColor(INK).text(`Statement · ${opts.monthLabel}`, 300, 40, { width: 255, align: 'right' });
    doc.font(regular).fontSize(9).fillColor(MUTED).text(opts.holder, 300, 60, { width: 255, align: 'right' });
  };
  header();

  ([['Money in', s.moneyIn, OK], ['Money out', s.moneyOut, INK], ['Fees paid', s.fees, MUTED]] as const).forEach(([l, v, c], i) => {
    const x = 40 + i * 175;
    doc.roundedRect(x, 92, 165, 52, 6).strokeColor(LINE).stroke();
    doc.font(regular).fontSize(9).fillColor(MUTED).text(l, x + 10, 102);
    doc.font(bold).fontSize(13).fillColor(c).text(money(v), x + 10, 118);
  });

  let y = 166;
  const tableHead = () => {
    doc.rect(40, y, 515, 22).fill(NAVY);
    doc.font(bold).fontSize(9).fillColor('#FFFFFF');
    doc.text('Date', 48, y + 7, { width: 55 }).text('Description', 110, y + 7, { width: 235 }).text('Fee', 350, y + 7, { width: 85, align: 'right' }).text('Amount', 440, y + 7, { width: 107, align: 'right' });
    y += 22;
  };
  tableHead();
  if (!s.rows.length) doc.font(regular).fontSize(10).fillColor(MUTED).text('No money moved this month.', 40, y + 24, { width: 515, align: 'center' });
  for (const r of s.rows) {
    const detail = [r.title, r.note].filter(Boolean).join('\n').replaceAll('₦', 'NGN ');
    // Bound individual fragments, preserving every character and allowing continued rows.
    const fragments: string[] = []; let remaining = detail;
    while (remaining.length > 280) {
      const boundary = remaining.lastIndexOf(' ', 280); const end = boundary >= 140 ? boundary : 280;
      fragments.push(remaining.slice(0, end)); remaining = remaining.slice(end).trimStart();
    }
    fragments.push(remaining);
    for (let part = 0; part < fragments.length; part++) {
      doc.font(regular).fontSize(9);
      const height = Math.max(34, doc.heightOfString(fragments[part], { width: 235 }) + 16);
      if (y + height > 760) { doc.addPage(); header(); y = 96; tableHead(); }
      const d = new Date(r.at);
      if (part === 0) doc.fillColor(INK).text(Number.isNaN(d.getTime()) ? '—' : d.toLocaleDateString('en-GB', { day: 'numeric', month: 'short', timeZone: 'Africa/Lagos' }), 48, y + 7, { width: 55 });
      doc.fillColor(part === 0 ? INK : MUTED).text(fragments[part], 110, y + 7, { width: 235 });
      if (part === 0) {
        doc.fillColor(INK).text(r.fee ? money(r.fee) : '', 350, y + 7, { width: 85, align: 'right' });
        doc.fillColor(r.amount > 0 ? OK : INK).text((r.amount > 0 ? '+' : '−') + money(r.amount), 440, y + 7, { width: 107, align: 'right' });
      }
      doc.moveTo(40, y + height).lineTo(555, y + height).strokeColor(DIV).stroke();
      y += height;
    }
  }

  const range = doc.bufferedPageRange();
  for (let i = range.start; i < range.start + range.count; i++) {
    doc.switchToPage(i);
    doc.moveTo(40, 780).lineTo(555, 780).strokeColor(LINE).stroke();
    doc.font(regular).fontSize(7).fillColor(MUTED).text('Funds are held in escrow until released, refunded or decided by Cleer. Amounts in Nigerian naira.', 40, 788, { width: 410, lineBreak: false });
    doc.text(`Page ${i + 1} of ${range.count}`, 455, 788, { width: 100, lineBreak: false, align: 'right' });
  }
  doc.end();
  return done;
}
