import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/overview_page.dart';
import 'package:cleer_admin/ui/pages/transactions_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class DataApi extends AdminApi {
  bool fail = false;
  final calls = <Map<String, dynamic>>[];
  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(
    String view, [
    Map<String, dynamic> params = const {},
  ]) async {
    calls.add({'view': view, ...params});
    if (view == 'transactions') {
      if (fail) throw AdminError('READ_FAILED', 'Data could not be loaded');
      if ((params['q'] as String?)?.isNotEmpty == true ||
          params['status'] != null)
        return <Map>[];
      return [
        for (var i = 0; i < 6; i++)
          {
            'id': '$i',
            'code': 'QA$i',
            'description': 'Customer agreement',
            'amount': 500,
            'status': 'AWAITING_RECIPIENT',
            'category': 'Goods',
            'createdAt': '2026-10-01T12:00:00Z',
          },
      ];
    }
    if (view == 'overview')
      return {
        'analytics': {
          'days': params['days'],
          'agreementCount': params['days'] == 0 ? 6 : 0,
          'agreementValue': 3000,
          'paidVolume': 0,
          'paymentCount': 0,
          'cleerRevenue': 0,
          'newUsers': 3,
          'daily': [
            {'day': '2026-11-13', 'value': 0, 'count': 0},
          ],
          'funnel': [],
          'categories': {},
          'paymentMethods': {},
        },
        'inEscrow': 0,
        'openDisputes': 3,
        'kycQueue': 14,
        'disputesReplyOverdue': 2,
        'openExceptions': 0,
        'highExceptions': 0,
      };
    throw StateError(view);
  }
}

void main() {
  Future<void> pump(WidgetTester tester, Widget page, DataApi api) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminApiProvider.overrideWithValue(api),
          sessionProvider.overrideWith(
            (ref) async => const StaffSession(
              id: 'staff',
              name: 'Staff',
              email: 'staff@example.com',
              role: 'SUPPORT_AGENT',
              permissions: {'support.reply'},
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: page),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'overview defaults to all time and shows older agreement count on a phone',
    (tester) async {
      final api = DataApi();
      await pump(tester, const OverviewPage(), api);
      expect(api.calls.firstWhere((c) => c['view'] == 'overview')['days'], 0);
      expect(find.text('All time'), findsWidgets);
      expect(find.textContaining(RegExp('6 transactions', caseSensitive: false)), findsOneWidget);
      // Admin-Overview: the board's words, and when the figures were read.
      for (final t in ['Paid volume', 'New users']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      // The queue sits further down on a phone: make the phone tall enough to build it.
      tester.view.physicalSize = const Size(390, 4000);
      await tester.pumpAndSettle();
      expect(find.text('Waiting on the team'), findsOneWidget);
      // ID reviews are counted inside "Awaiting review" with business checks and waiting support chats.
      expect(find.text('Awaiting review'), findsOneWidget);
      expect(find.text('2 with a reply overdue'), findsOneWidget);
      expect(find.byKey(const Key('overview-updated')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('revenue as a share of paid volume, or nothing when nothing was paid', () {
    expect(revenueShare(2860000, 142900000), '2% of paid volume');
    expect(revenueShare(150, 10000), '1.5% of paid volume');
    expect(revenueShare(0, 0), isNull);
  });
  testWidgets(
    'transactions show total and clear an empty search without overflowing on a phone',
    (tester) async {
      final api = DataApi();
      await pump(tester, const TransactionsPage(), api);
      expect(find.text('Showing 6 agreements'), findsOneWidget);
      expect(find.textContaining('QA0'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'missing');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Clear filters'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Showing 6 agreements'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'a read error is displayed as an error rather than an empty transactions list',
    (tester) async {
      final api = DataApi()..fail = true;
      await pump(tester, const TransactionsPage(), api);
      expect(find.text('Data could not be loaded'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Showing 0 agreements'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
