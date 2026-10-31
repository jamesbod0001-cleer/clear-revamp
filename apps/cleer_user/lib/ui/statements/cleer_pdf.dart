import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// v6 · F7 PDF receipts + statements (view in-app with PdfPreview, download/share via Printing.sharePdf).
/// pubspec: pdf: ^3.11.1, printing: ^5.13.4
/// Fonts: Rethink Sans from the cleer_ui package (already bundled, contains ₦) — works offline.
abstract final class CleerPdf {
  static const _navy = PdfColor.fromInt(0xFF030551), _ink = PdfColor.fromInt(0xFF1C211C), _muted = PdfColor.fromInt(0xFF6D716D);
  static const _line = PdfColor.fromInt(0xFFE6E8EB), _div = PdfColor.fromInt(0xFFF0F1F3), _ok = PdfColor.fromInt(0xFF005833);
  static final _ngn = NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0);
  static String naira(num? n) => _ngn.format(n ?? 0);

  /// Bundled brand fonts first (offline, contains ₦); Noto Sans from Google Fonts as fallback (also has ₦).
  static Future<pw.Font> _font(String asset, Future<pw.Font> Function() fallback) async {
    try { return pw.Font.ttf(await rootBundle.load(asset)); } catch (_) { return fallback(); }
  }
  static pw.ThemeData? _cachedTheme;
  static pw.Font? _cachedMono;

  static Future<pw.ThemeData> _theme() async => _cachedTheme ??= pw.ThemeData.withFont(
        base: await _font('packages/cleer_ui/assets/fonts/Rethink_Sans/RethinkSans-Regular.ttf', PdfGoogleFonts.notoSansRegular),
        bold: await _font('packages/cleer_ui/assets/fonts/Rethink_Sans/RethinkSans-SemiBold.ttf', PdfGoogleFonts.notoSansBold),
      );

  static Future<pw.Font> _mono() async => _cachedMono ??= await _font('packages/cleer_ui/assets/fonts/Rethink_Sans/RethinkSans-Medium.ttf', PdfGoogleFonts.jetBrainsMonoMedium);

  static pw.Widget _header(String title, String sub) => pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text('Cleer', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: _navy)),
          pw.SizedBox(height: 2),
          pw.Text('Escrow payments · cleer.ng', style: const pw.TextStyle(fontSize: 9, color: _muted)),
        ])),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text(title, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: _ink)),
          pw.Text(sub, style: const pw.TextStyle(fontSize: 9, color: _muted)),
        ]),
      ]);

  static pw.Widget _footer(pw.Context c) => pw.Container(
        padding: const pw.EdgeInsets.only(top: 8),
        decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _line))),
        child: pw.Row(children: [
          pw.Expanded(child: pw.Text('Funds are held in escrow until released, refunded or decided by Cleer. Questions: Help & support in the Cleer app.', style: const pw.TextStyle(fontSize: 8, color: _muted))),
          pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: _muted)),
        ]),
      );

  /// Receipt from growthAction('receipt') output.
  static Future<Uint8List> receipt(Map<String, dynamic> m, {required String counterpartyName, required String holderName, required List<(String, String)> rows, required String statusLabel}) async {
    final theme = await _theme(), mono = await _mono();
    final out = m['direction'] == 'OUT';
    final date = DateTime.tryParse(m['fundedAt'] as String? ?? '')?.toLocal();
    final doc = pw.Document(title: 'Cleer receipt #${m['code']}', author: 'Cleer', creator: 'Cleer');
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4, theme: theme, margin: const pw.EdgeInsets.all(40),
      build: (c) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        _header('Receipt', '#${m['code']}'),
        pw.SizedBox(height: 28),
        pw.Container(
          padding: const pw.EdgeInsets.all(20),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(10)),
          child: pw.Column(children: [
            pw.Container(padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 3), decoration: pw.BoxDecoration(color: PdfColor.fromInt(0xFFEEFDF3), borderRadius: pw.BorderRadius.circular(10)), child: pw.Text(statusLabel, style: pw.TextStyle(fontSize: 9, color: _ok, fontWeight: pw.FontWeight.bold))),
            pw.SizedBox(height: 8),
            pw.Text(naira(m['amount'] as num?), style: pw.TextStyle(fontSize: 30, fontWeight: pw.FontWeight.bold, color: _ink)),
            pw.SizedBox(height: 4),
            pw.Text('${out ? '$holderName paid $counterpartyName' : '$counterpartyName paid $holderName'}${date == null ? '' : ' · ${DateFormat('d MMM yyyy, h:mm a').format(date)}'}', style: const pw.TextStyle(fontSize: 10, color: _muted)),
          ]),
        ),
        pw.SizedBox(height: 16),
        pw.Table(
          columnWidths: {0: const pw.FlexColumnWidth(2), 1: const pw.FlexColumnWidth(3)},
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _div)),
          children: [
            for (final r in rows) pw.TableRow(children: [
              pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 8), child: pw.Text(r.$1, style: const pw.TextStyle(fontSize: 10, color: _muted))),
              pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 8), child: pw.Text(r.$2, textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 10, color: _ink))),
            ]),
          ],
        ),
        pw.Divider(color: _line),
        pw.Row(children: [
          pw.Expanded(child: pw.Text('Total', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold))),
          pw.Text(naira(m['total'] as num?), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        ]),
        pw.SizedBox(height: 16),
        pw.Container(
          padding: const pw.EdgeInsets.all(10), color: PdfColor.fromInt(0xFFF6F7F9),
          child: pw.Row(children: [
            pw.Expanded(child: pw.Text('Cleer escrow reference', style: const pw.TextStyle(fontSize: 9, color: _muted))),
            pw.Text('#${m['code']}', style: pw.TextStyle(font: mono, fontSize: 10, color: PdfColor.fromInt(0xFF365287))),
          ]),
        ),
        pw.Spacer(),
        _footer(c),
      ]),
    ));
    return doc.save();
  }

  /// Monthly statement from growthAction('statement') output.
  static Future<Uint8List> statement(Map<String, dynamic> m, {required String holderName, required String monthLabel, String? payoutBank}) async {
    final theme = await _theme();
    final rows = ((m['rows'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final doc = pw.Document(title: 'Cleer statement $monthLabel', author: 'Cleer', creator: 'Cleer');
    pw.Widget box(String l, num? v, PdfColor c) => pw.Expanded(child: pw.Container(
          margin: const pw.EdgeInsets.only(right: 8), padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(8)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [pw.Text(l, style: const pw.TextStyle(fontSize: 9, color: _muted)), pw.SizedBox(height: 2), pw.Text(naira(v), style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: c))]),
        ));
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4, theme: theme, margin: const pw.EdgeInsets.all(40),
      header: (c) => pw.Padding(padding: const pw.EdgeInsets.only(bottom: 16), child: _header('Statement · $monthLabel', '$holderName${payoutBank == null ? '' : ' · $payoutBank'}')),
      footer: _footer,
      build: (c) => [
        pw.Row(children: [box('Money in', m['moneyIn'] as num?, _ok), box('Money out', m['moneyOut'] as num?, _ink), box('Fees paid', m['fees'] as num?, _muted)]),
        pw.SizedBox(height: 16),
        if (rows.isEmpty)
          pw.Padding(padding: const pw.EdgeInsets.all(24), child: pw.Center(child: pw.Text('No money moved this month.', style: const pw.TextStyle(color: _muted))))
        else
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Description', 'Fee', 'Amount'],
            data: [
              for (final r in rows) [
                DateFormat('d MMM').format(DateTime.parse(r['at'] as String).toLocal()),
                '${r['title']}${(r['note'] as String?)?.isNotEmpty == true ? '\n${r['note']}' : ''}',
                (r['fee'] as num? ?? 0) > 0 ? naira(r['fee'] as num) : '',
                '${(r['amount'] as num) > 0 ? '+' : '−'}${naira((r['amount'] as num).abs())}',
              ],
            ],
            headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: _navy),
            cellStyle: const pw.TextStyle(fontSize: 9, color: _ink),
            cellAlignments: {0: pw.Alignment.topLeft, 1: pw.Alignment.topLeft, 2: pw.Alignment.topRight, 3: pw.Alignment.topRight},
            columnWidths: {0: const pw.FixedColumnWidth(48), 1: const pw.FlexColumnWidth(4), 2: const pw.FixedColumnWidth(60), 3: const pw.FixedColumnWidth(80)},
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _div))),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          ),
        pw.SizedBox(height: 12),
        pw.Text('Generated ${DateFormat('d MMM yyyy, h:mm a').format(DateTime.now())}. Amounts in Nigerian naira.', style: const pw.TextStyle(fontSize: 8, color: _muted)),
      ],
    ));
    return doc.save();
  }

  /// Download / share. On iOS & Android opens the share sheet (Save to Files / Drive / WhatsApp); on web downloads the file.
  static Future<void> download(Uint8List bytes, String filename) => Printing.sharePdf(bytes: bytes, filename: filename);
}

