import 'dart:io';
import 'package:cleer/ui/statements/cleer_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('receipt keeps kobo and paginates long item and refund details', () async {
    expect(CleerPdf.naira(1234.56), contains('1,234.56'));
    for (final long in [false, true]) {
      final bytes = await CleerPdf.receipt(
        {'code': 'CL-2026-1042', 'amount': 12500.75, 'total': 12688.26, 'direction': 'OUT', 'status': 'FUNDED', 'fundedAt': '2026-11-14T14:30:00Z'},
        counterpartyName: 'Olabode James Akintola', holderName: 'Kunle Oladipo', statusLabel: 'Held in escrow',
        rows: [('Item', long ? List.filled(80, 'Delivery of a stabilizer, inspected and accepted under the agreed terms.').join(' ') : 'Voltage stabilizer'), ('Gateway fee', '₦187.51'), if (long) ...List.generate(30, (i) => ('Refund ${i + 1}', '₦100.25 · Pending provider confirmation'))],
      );
      expect(bytes.length, greaterThan(1000));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      await File('${Directory.systemTemp.path}/cleer-receipt-${long ? 'long' : 'standard'}.pdf').writeAsBytes(bytes);
    }
  });

  test('confirmed sales can be exported with the sales-only PDF layout', () async {
    final bytes = await CleerPdf.statement(
      {
        'moneyIn': 1250.50,
        'hasEstimatedDates': true,
        'rows': [
          {
            'at': '2025-10-05T00:00:00Z',
            'title': 'Ankara fabric',
            'note': 'ABCD-EFGH-JKLM',
            'amount': 1250.50,
            'fee': 0,
          },
        ],
      },
      holderName: 'Ada Okoro',
      monthLabel: 'October 2025',
      salesOnly: true,
    );
    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
