import 'package:cleer/domain/providers/v6/v6_providers.dart' show statementProvider;
import 'package:cleer/ui/statements/statement_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

final _rows = <Map<String, dynamic>>[
  {'at': '2026-12-08T10:00:00Z', 'title': 'iPhone 13, 128 GB', 'note': 'Adaeze Okafor', 'amount': -450000, 'fee': 9000},
  {'at': '2026-12-05T10:00:00Z', 'title': 'Logo design', 'note': 'Bisi Ade', 'amount': 20000, 'fee': 0},
];

void main() {
  test('Statements-List: bought keeps money out, sold keeps money in', () {
    expect(filterStatementRows(_rows, StatementFilter.bought).map((r) => r['title']), ['iPhone 13, 128 GB']);
    expect(filterStatementRows(_rows, StatementFilter.sold).map((r) => r['title']), ['Logo design']);
    expect(filterStatementRows(_rows, StatementFilter.all), hasLength(2));
  });

  testWidgets('Statements-List: Bought, Sold and All, with You paid and Paid to you', (tester) async {
    await pumpScreen(tester, const StatementScreen(month: '2026-12'), size: const Size(390, 1400), overrides: [
      ...guestOverrides,
      statementProvider('2026-12').overrideWith((ref) async => {'moneyIn': 20000, 'moneyOut': 450000, 'fees': 9000, 'rows': _rows}),
    ]);
    await tester.pump();
    expect(find.text('You paid'), findsOneWidget);
    expect(find.text('Paid to you'), findsOneWidget);
    expect(find.text('Logo design'), findsOneWidget);
    await tester.tap(find.text('Bought'));
    await tester.pump();
    expect(find.text('Logo design'), findsNothing);
    expect(find.text('iPhone 13, 128 GB'), findsOneWidget);
    await tester.tap(find.text('Sold'));
    await tester.pump();
    expect(find.text('Logo design'), findsOneWidget);
    expect(find.text('iPhone 13, 128 GB'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Statements-List: a long month builds its rows as they scroll into view', (tester) async {
    final many = [
      for (var i = 0; i < 400; i++) {'at': '2026-12-08T10:00:00Z', 'title': 'Sale $i', 'note': 'Buyer', 'amount': 1000 + i, 'fee': 0},
    ];
    await pumpScreen(tester, const StatementScreen(month: '2026-12'), size: const Size(390, 900), overrides: [
      ...guestOverrides,
      statementProvider('2026-12').overrideWith((ref) async => {'moneyIn': 400000, 'moneyOut': 0, 'fees': 0, 'rows': many}),
    ]);
    await tester.pump();
    expect(find.text('Sale 0'), findsOneWidget);
    // Only the rows on screen (and a little beyond) exist; the last one is built when it is scrolled to.
    expect(find.text('Sale 399'), findsNothing);
    expect(find.byKey(const ValueKey('statement-row-399')), findsNothing);
    await tester.scrollUntilVisible(find.text('Sale 399'), 800, scrollable: find.byType(Scrollable).first);
    expect(find.text('Sale 399'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
