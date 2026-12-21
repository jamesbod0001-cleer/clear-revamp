import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// v6 · F7 PDF receipts + statements (view in-app with PdfPreview, download/share via Printing.sharePdf).
/// pubspec: pdf: ^3.11.1, printing: ^5.13.4
/// Fonts: Rethink Sans from the cleer_ui package (already bundled, uses ISO currency text) — works offline.
abstract final class CleerPdf {
  static const _navy = PdfColor.fromInt(0xFF030551), _ink = PdfColor.fromInt(0xFF1C211C), _muted = PdfColor.fromInt(0xFF6D716D);
  static const _line = PdfColor.fromInt(0xFFE6E8EB), _div = PdfColor.fromInt(0xFFF0F1F3), _ok = PdfColor.fromInt(0xFF005833);
  static final _ngn = NumberFormat.currency(locale: 'en_NG', symbol: 'NGN ', decimalDigits: 2);
  static String naira(num? n) => _ngn.format(n ?? 0);

  /// Bundled brand fonts first (offline, uses ISO currency text); Noto Sans from Google Fonts as fallback (also has ₦).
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
          pw.Text(tr.cleer, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: _navy)),
          pw.SizedBox(height: 2),
          pw.Text(tr.escrowPaymentsCleerNg, style: const pw.TextStyle(fontSize: 9, color: _muted)),
        ])),
        pw.SizedBox(width: 16),
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text(title, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: _ink)),
          pw.Text(sub, textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 9, color: _muted)),
        ])),
      ]);

  static pw.Widget _footer(pw.Context c) => pw.Container(
        padding: const pw.EdgeInsets.only(top: 8),
        decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _line))),
        child: pw.Row(children: [
          pw.Expanded(child: pw.Text(tr.fundsAreHeldInEscrowUntil, style: const pw.TextStyle(fontSize: 8, color: _muted))),
          pw.Text(tr.pageOf('${c.pageNumber}', '${c.pagesCount}'), style: const pw.TextStyle(fontSize: 8, color: _muted)),
        ]),
      );

  /// Receipt from growthAction('receipt') output.
  static Future<Uint8List> receipt(Map<String, dynamic> m, {required String counterpartyName, required String holderName, required List<(String, String)> rows, required String statusLabel}) async {
    final theme = await _theme(), mono = await _mono();
    final out = m['direction'] == 'OUT';
    final date = DateTime.tryParse(m['fundedAt'] as String? ?? '')?.toUtc().add(const Duration(hours: 1));
    final doc = pw.Document(title: tr.cleerReceipt('${m['code']}'), author: tr.cleer, creator: tr.cleer);
    final code = '${m['code'] ?? '—'}';
    final buyer = out ? holderName : counterpartyName;
    final seller = out ? counterpartyName : holderName;
    final successful = m['status'] == 'RELEASED';
    final statusColor = successful ? _ok : _navy;
    final detailRows = <(String, String)>[];
    // Keep each table row short enough to fit a page, without discarding long descriptions.
    for (final row in [(tr.buyer, buyer), (tr.seller, seller), ...rows.where((r) => r.$1 != tr.buyer && r.$1 != tr.seller)]) {
      final value = row.$2.trim().isEmpty ? '—' : row.$2.replaceAll('₦', 'NGN ');
      var remaining = value;
      var first = true;
      while (remaining.isNotEmpty) {
        var end = remaining.length <= 360 ? remaining.length : remaining.lastIndexOf(RegExp(r'\s'), 360);
        if (end < 180 && remaining.length > 360) end = 360;
        detailRows.add((first ? row.$1 : '', remaining.substring(0, end)));
        remaining = remaining.substring(end).trimLeft();
        first = false;
      }
    }
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4, theme: theme, maxPages: 200,
      margin: const pw.EdgeInsets.fromLTRB(40, 36, 40, 36),
      header: (c) => pw.Padding(padding: const pw.EdgeInsets.only(bottom: 20), child: _header(tr.receipt, '#$code')),
      footer: _footer,
      build: (c) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(20),
          decoration: pw.BoxDecoration(color: PdfColor.fromInt(0xFFF6F7FB), border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(10)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Text(statusLabel, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 10, color: statusColor, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            pw.SizedBox(height: 44, child: pw.FittedBox(child: pw.Text(naira(m['amount'] as num?), style: pw.TextStyle(fontSize: 30, fontWeight: pw.FontWeight.bold, color: _ink)))),
            if (date != null) ...[
              pw.SizedBox(height: 6),
              pw.Text('${DateFormat('d MMM yyyy, h:mm a').format(date)} WAT', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9, color: _muted)),
            ],
          ]),
        ),
        pw.SizedBox(height: 18),
        pw.Table(
          columnWidths: {0: const pw.FlexColumnWidth(2), 1: const pw.FlexColumnWidth(3)},
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _div)),
          children: [
            for (final r in detailRows) pw.TableRow(children: [
              pw.Padding(padding: const pw.EdgeInsets.fromLTRB(0, 9, 14, 9), child: pw.Text(r.$1, style: const pw.TextStyle(fontSize: 10, color: _muted))),
              pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 9), child: pw.Text(r.$2, textAlign: r.$1 == tr.item || r.$1.isEmpty || r.$2.length > 90 ? pw.TextAlign.left : pw.TextAlign.right, style: const pw.TextStyle(fontSize: 10, color: _ink))),
            ]),
          ],
        ),
        pw.SizedBox(height: 14),
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(8)),
          child: pw.Row(children: [
            pw.Expanded(child: pw.Text(tr.total, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold))),
            pw.Expanded(child: pw.Text(naira(m['total'] as num?), textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold))),
          ]),
        ),
        pw.SizedBox(height: 14),
        pw.Text(tr.cleerEscrowReference, style: const pw.TextStyle(fontSize: 9, color: _muted)),
        pw.SizedBox(height: 4),
        pw.Text('#$code', style: pw.TextStyle(font: mono, fontSize: 10, color: _navy)),
      ],
    ));
    return doc.save();
  }

  /// Monthly statement from growthAction('statement') output.
  static Future<Uint8List> statement(Map<String, dynamic> m, {required String holderName, required String monthLabel, String? payoutBank, bool salesOnly = false}) async {
    final theme = await _theme();
    final rows = ((m['rows'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final title = salesOnly ? '${tr.businessSalesStatement} · $monthLabel' : tr.statement(monthLabel);
    final doc = pw.Document(title: salesOnly ? title : tr.cleerStatement(monthLabel), author: tr.cleer, creator: tr.cleer);
    pw.Widget box(String l, num? v, PdfColor c) => pw.Expanded(child: pw.Container(
          margin: const pw.EdgeInsets.only(right: 8), padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(8)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [pw.Text(l, style: const pw.TextStyle(fontSize: 9, color: _muted)), pw.SizedBox(height: 2), pw.Text(naira(v), style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: c))]),
        ));
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4, theme: theme, margin: const pw.EdgeInsets.all(40),
      header: (c) => pw.Padding(padding: const pw.EdgeInsets.only(bottom: 16), child: _header(title, '$holderName${payoutBank == null ? '' : ' · $payoutBank'}')),
      footer: _footer,
      build: (c) => [
        pw.Row(children: [
          box(salesOnly ? tr.businessSalesPaid : tr.moneyIn, m['moneyIn'] as num?, _ok),
          if (!salesOnly) ...[
            box(tr.moneyOut, m['moneyOut'] as num?, _ink),
            box(tr.feesPaid, m['fees'] as num?, _muted),
          ],
        ]),
        if (salesOnly) ...[
          pw.SizedBox(height: 8),
          pw.Text(tr.businessSalesStatementScope, style: const pw.TextStyle(fontSize: 8, color: _muted)),
          if (m['hasEstimatedDates'] == true)
            pw.Text(tr.businessOlderPayoutDates, style: const pw.TextStyle(fontSize: 8, color: _muted)),
        ],
        pw.SizedBox(height: 16),
        if (rows.isEmpty)
          pw.Padding(padding: const pw.EdgeInsets.all(24), child: pw.Center(child: pw.Text(tr.noMoneyMovedThisMonth, style: const pw.TextStyle(color: _muted))))
        else
          pw.TableHelper.fromTextArray(
            headers: [tr.date, tr.description, tr.paymentFee, tr.amount],
            data: [
              for (final r in rows) [
                DateTime.tryParse('${r['at'] ?? ''}') == null ? '—' : DateFormat('d MMM').format(DateTime.parse(r['at'] as String).toUtc().add(const Duration(hours: 1))),
                '${r['title']}${(r['note'] as String?)?.isNotEmpty == true ? '\n${r['note']}' : ''}'.replaceAll('₦', 'NGN '),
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
        pw.Text(tr.generatedAmountsInNigerianNaira('${DateFormat('d MMM yyyy, h:mm a').format(DateTime.now().toUtc().add(const Duration(hours: 1))) + ' WAT'}'), style: const pw.TextStyle(fontSize: 8, color: _muted)),
      ],
    ));
    return doc.save();
  }

  /// A document of headed sections, each a list of (label, text) rows (label may be empty). Used for a dispute's
  /// complaint pack (disputes/widgets/dispute_complaint_pack.dart). The ₦ sign is written NGN, as elsewhere here.
  static Future<Uint8List> sections({required String title, required String sub, required List<(String, List<(String, String)>)> sections, String? note}) async {
    final theme = await _theme();
    String plain(String s) => s.replaceAll('₦', 'NGN ');
    final doc = pw.Document(title: title, author: tr.cleer, creator: tr.cleer);
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4, theme: theme, margin: const pw.EdgeInsets.all(40),
      header: (c) => pw.Padding(padding: const pw.EdgeInsets.only(bottom: 16), child: _header(title, sub)),
      footer: _footer,
      build: (c) => [
        for (final (heading, rows) in sections) ...[
          pw.Text(heading, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _navy)),
          pw.SizedBox(height: 6),
          for (final (label, text) in rows)
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(vertical: 5),
              decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _div))),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                if (label.isNotEmpty) pw.SizedBox(width: 130, child: pw.Text(plain(label), style: const pw.TextStyle(fontSize: 9, color: _muted))),
                pw.Expanded(child: pw.Text(plain(text), style: const pw.TextStyle(fontSize: 9, color: _ink))),
              ]),
            ),
          pw.SizedBox(height: 14),
        ],
        if (note != null) pw.Text(plain(note), style: const pw.TextStyle(fontSize: 8, color: _muted)),
      ],
    ));
    return doc.save();
  }

  /// Download / share. On iOS & Android opens the share sheet (Save to Files / Drive / WhatsApp); on web downloads the file.
  static Future<void> download(Uint8List bytes, String filename) => Printing.sharePdf(bytes: bytes, filename: filename);
}

