import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bank list puts popular banks first, trims names and drops duplicates', () {
    final banks = organiseBanks(const [
      Bank(id: '1', code: '090', name: ' AL-Barakah Microfinance Bank'),
      Bank(id: '2', code: '044', name: 'Access Bank'),
      Bank(id: '3', code: '999992', name: 'OPay'),
      Bank(id: '4', code: '044', name: 'Access Bank'),
      Bank(id: '5', code: '001', name: 'Aaa Finance'),
    ]);
    expect(banks.map((b) => b.name), ['OPay', 'Access Bank', 'Aaa Finance', 'AL-Barakah Microfinance Bank']);
  });
}
