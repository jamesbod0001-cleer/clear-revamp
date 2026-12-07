import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/ui/business/tools/real_tools.dart';
import 'package:cleer/ui/business/tools/staff_tools.dart';
import 'package:cleer/ui/statements/statement_screens.dart';
import 'package:cleer/ui/support/view_model/support_chat_view_model.dart';
import 'package:cleer_api/cleer_api.dart'
    show growthRepositoryProvider, storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Profile extends UserProfile {
  @override
  User? build() => SampleData.guestUser;
  void switchTo(User? user) => state = AsyncData(user);
}

class _Statements extends Fake implements GrowthRepository {
  int moneyIn = 5000;
  int calls = 0;
  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    calls++;
    return Success({'month': payload['month'], 'rows': [], 'moneyIn': moneyIn});
  }
}

class _Receipts extends Fake implements GrowthRepository {
  _Receipts(this.status, this.total);
  final String status;
  final num total;
  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async => Success({
    'code': 'ABCD',
    'item': 'Shoes',
    'amount': 10000,
    'direction': 'IN',
    'status': status,
    'fundedAt': '2026-11-03T10:00:00.000Z',
    'gatewayFee': 200,
    'feeBearer': 'RECIPIENT',
    'cleerFee': 0,
    'total': total,
    'refunds': [],
  });
}

class _Shop extends Fake implements StorefrontRepository {
  _Shop(this.reply);
  ResultDart<Map<String, dynamic>, DataFailure> Function(String action) reply;
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async => reply(action);
}

void main() {
  test('a statement is loaded again for the next person who signs in', () async {
    final repo = _Statements();
    final c = ProviderContainer(
      overrides: [
        userProfileProvider.overrideWith(_Profile.new),
        growthRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(statementProvider('2026-11'), (_, _) {});
    addTearDown(sub.close);
    expect((await c.read(statementProvider('2026-11').future))['moneyIn'], 5000);

    repo.moneyIn = 0;
    (c.read(userProfileProvider.notifier) as _Profile).switchTo(
      SampleData.guestUser.copyWith(id: 'someone-else'),
    );
    await Future<void>.delayed(Duration.zero);
    expect((await c.read(statementProvider('2026-11').future))['moneyIn'], 0);
    expect(repo.calls, 2);
  });

  test('Nigerian numbers are read however they are typed or pasted', () {
    for (final typed in [
      '08031234567',
      '8031234567',
      '2348031234567',
      '+2348031234567',
      '+234 803 123 4567',
      '+23408031234567',
      '0803 123 4567',
    ]) {
      expect(nigerianNational(typed), '8031234567', reason: typed);
    }
    expect(nigerianNational('0803123456'), isNull);
    expect(nigerianNational('+234 803 123 45678'), isNull);
  });

  test('Ava chat counts as idle only when the chat itself has not been used', () {
    final now = DateTime(2026, 12, 2, 12);
    expect(avaChatIdle(null, now), isTrue);
    expect(avaChatIdle(now.subtract(const Duration(minutes: 1)), now), isFalse);
    expect(avaChatIdle(now.subtract(const Duration(minutes: 3)), now), isTrue);
  });

  testWidgets('a seller\'s receipt promises a payout only while one is due', (tester) async {
    Future<void> show(String status, num total) async {
      await pumpScreen(
        tester,
        ReceiptScreen(key: ValueKey(status), agreementId: status, counterpartyName: 'Ada Obi'),
        overrides: [
          userProfileProvider.overrideWith(_Profile.new),
          growthRepositoryProvider.overrideWithValue(_Receipts(status, total)),
        ],
      );
      await tester.pumpAndSettle();
    }

    await show('FUNDED', 9800);
    expect(find.text('Will be paid to'), findsOneWidget);
    expect(find.text('Paid out to'), findsNothing);

    await show('RELEASED', 9800);
    expect(find.text('Paid out to'), findsOneWidget);
    expect(find.text('Will be paid to'), findsNothing);

    for (final status in ['CANCELLED', 'REJECTED', 'DISPUTED']) {
      await show(status, 0);
      expect(find.text('Will be paid to'), findsNothing, reason: status);
      expect(find.text('Paid out to'), findsNothing, reason: status);
      expect(find.text('Your payout bank'), findsNothing, reason: status);
    }
  });

  testWidgets('a customers list that failed to load says so, with a way to retry', (
    tester,
  ) async {
    var down = true;
    await pumpScreen(
      tester,
      const RealCustomersScreen(),
      overrides: [
        storefrontRepositoryProvider.overrideWithValue(
          _Shop((action) => down
              ? const Failure(DataFailure.unknown(code: 'TIMEOUT'))
              : action == 'warmLeads'
              ? const Success({'leads': []})
              : const Success({'buyers': 7, 'repeatBuyers': 2, 'quietBuyers': 1})),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Customers appear here once'), findsNothing);
    expect(find.text('We could not load this'), findsOneWidget);
    down = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('We could not load this'), findsNothing);
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('a seller with no shop still sees the plain empty note', (tester) async {
    await pumpScreen(
      tester,
      const RealCustomersScreen(),
      overrides: [
        storefrontRepositoryProvider.overrideWithValue(
          _Shop((_) => const Failure(DataFailure.notFound())),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Customers appear here once'), findsOneWidget);
    expect(find.text('We could not load this'), findsNothing);
  });

  testWidgets('a staff list that failed to load is not shown as "No staff yet"', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const RealStaffScreen(),
      overrides: [
        storefrontRepositoryProvider.overrideWithValue(
          _Shop((_) => const Failure(DataFailure.unknown(code: 'TIMEOUT'))),
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('No staff yet.'), findsNothing);
    expect(find.text('We could not load this'), findsOneWidget);
  });
}
