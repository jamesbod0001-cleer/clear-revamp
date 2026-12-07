import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/business/widgets/business_books_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Profile extends UserProfile {
  @override
  User? build() => null;
}

class _Books extends Fake implements GrowthRepository {
  Map<String, dynamic>? saved;

  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    switch (action) {
      case 'businessBooks':
        return Success({
          'moneyIn': 24000,
          'expenseTotal': saved == null ? 0 : 1250.50,
          'rows': [
            {
              'at': '2025-10-01T09:00:00Z',
              'title': 'Ankara fabric',
              'amount': 24000,
            },
          ],
          'expenses': [
            if (saved != null)
              {
                'id': 'expense',
                'description': saved!['description'],
                'spentOn': saved!['spentOn'],
                'amount': 1250.50,
              },
          ],
        });
      case 'saveBusinessExpense':
        saved = payload;
        return const Success({'ok': true});
      default:
        throw StateError('Unexpected action $action');
    }
  }
}

void main() {
  testWidgets('seller can record a naira expense without changing sales', (
    tester,
  ) async {
    final repo = _Books();
    await pumpScreen(
      tester,
      const BusinessBooksScreen(),
      overrides: [
        userProfileProvider.overrideWith(_Profile.new),
        growthRepositoryProvider.overrideWithValue(repo),
      ],
    );
    expect(find.text('₦24,000.00'), findsWidgets);
    final add = find.text('Record an expense');
    await tester.scrollUntilVisible(add, 180);
    await tester.tap(add);
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Packing tape');
    await tester.enterText(fields.at(1), '1250.50');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(repo.saved?['amountKobo'], 125050);
    expect(find.text('Packing tape'), findsOneWidget);
    expect(find.text('₦24,000.00'), findsWidgets);
  });
}
