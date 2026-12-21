import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/routing/admin_router.dart';
import 'package:cleer_admin/ui/pages/overview_page.dart';
import 'package:cleer_admin/ui/pages/stores_page.dart';
import 'package:cleer_admin/ui/pages/whatsapp_sales_page.dart';
import 'package:cleer_admin/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Map<String, dynamic> _overview() => {
      'counts': {'FUNDED': {'n': 2, 'value': 3000}},
      'inEscrow': 3000, 'openDisputes': 1, 'kycQueue': 2, 'openExceptions': 0, 'highExceptions': 0, 'disputesReplyOverdue': 0,
      'openTransactions': 7, 'waitingOnBuyer': 3, 'businessChecks': 1, 'supportWaiting': 4, 'awaitingReview': 7,
      'asOf': '2026-12-21T10:00:00Z',
      'analytics': {
        'days': 7, 'agreementValue': 1200, 'agreementCount': 4, 'paidVolume': 1000, 'paymentCount': 3, 'cleerRevenue': 110, 'gatewayFees': 30, 'newUsers': 5,
        'avgReleaseHours': 30, 'releasedCount': 2, 'feesWaived': 0,
        'previous': {'agreementValue': 1000, 'paidVolume': 1000, 'cleerRevenue': 100, 'newUsers': 0, 'avgReleaseHours': 40},
        'daily': [
          {'day': '2026-12-20', 'value': 500, 'count': 2, 'paid': 400, 'revenue': 50, 'users': 2, 'released': 100, 'held': 300},
          {'day': '2026-12-21', 'value': 700, 'count': 2, 'paid': 600, 'revenue': 60, 'users': 3, 'released': 200, 'held': 100},
        ],
        'categories': {}, 'paymentMethods': {},
        'funnel': [{'stage': 'created', 'count': 10}, {'stage': 'accepted', 'count': 8}, {'stage': 'funded', 'count': 4}, {'stage': 'ready', 'count': 3}, {'stage': 'released', 'count': 3}],
      },
    };

Map<String, dynamic> _insights() => {
      'computedAt': '2026-12-21T10:00:00Z', 'capped': [],
      'fees': {'charged': 110, 'providerCharges': 30, 'vat': 8.25, 'vatRate': 0.075, 'messageCost': 15, 'smsNgn': 5, 'whatsappNgn': 10,
        'messages': {'sms': 1, 'whatsapp': 1}, 'feesWaived': 0, 'left': 56.75, 'rule': '2.5% + ₦150 per deal, at least ₦250, at most ₦5,000.'},
      'signup': {'stages': [{'stage': 'phone', 'count': 10}, {'stage': 'code', 'count': 9}, {'stage': 'ninFound', 'count': 4}, {'stage': 'selfieMatched', 'count': 4}, {'stage': 'accountCreated', 'count': 4}],
        'failures': [{'name': 'NIN_NOT_FOUND', 'count': 5}]},
      'deliveries': [{'method': 'RIDER', 'count': 4, 'codeUsed': 3}],
      'accountsWithoutNin': {'total': 12, 'notified': 6, 'verifiedSinceAsked': 2, 'frozen': 1},
      'disputes': {'total': 1, 'byReason': [{'name': 'NOT_RECEIVED', 'count': 1}], 'outcomes': [{'name': 'OPEN', 'count': 1}]},
      'cities': [{'name': 'Lagos', 'count': 3}],
      'topSellers': [{'sellerId': 's', 'value': 900, 'count': 2, 'seller': {'name': 'Ada O.'}}],
      'operations': {'payoutSuccessRate': 98.5, 'medianPayoutMinutes': 12, 'cardFailureRate': 4, 'medianFirstReplyMinutes': null, 'fraudBlocked': null, 'inactive30': 40},
      'messages': {'sms': 1, 'whatsapp': 1},
    };

class _Api extends AdminApi {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async {
    calls.add((view, params));
    return switch (view) {
      'overview' => _overview(),
      'overviewInsights' => _insights(),
      'activityFeed' => {'items': [
          if (params['category'] == null || params['category'] == 'PAYMENTS') {'at': '2026-12-21T09:00:00Z', 'cat': 'PAYMENTS', 'view': 'transaction', 'text': 'Payment received by card', 'target': 'a1', 'amount': 5000},
          if (params['category'] == null) {'at': '2026-12-21T08:00:00Z', 'cat': 'SUPPORT', 'view': 'support', 'text': 'Customer waiting for a person (WhatsApp)', 'target': 't1', 'amount': null},
        ]},
      'stores' => {'summary': {'LIVE': 1, 'SUSPENDED': 1}, 'stores': [
          {'id': 'st1', 'name': 'Ada Gadgets', 'handle': 'adagadgets', 'status': 'LIVE', 'ownerId': 'u1', 'seller': {'name': 'Ada O.'}, 'listings': 3, 'views': 40, 'orders': 2, 'salesValue': 9000},
          {'id': 'st2', 'name': 'Bola Wears', 'handle': 'bola', 'status': 'SUSPENDED', 'ownerId': 'u2', 'seller': {'name': 'Bola A.'}, 'listings': 1, 'views': 2, 'orders': 0, 'salesValue': 0},
        ]},
      'whatsappSales' => {'partial': false, 'totals': {'deals': 1, 'paid': 1, 'paidValue': 2000, 'released': 0},
          'rows': [{'id': 'wa1', 'code': 'WA01-AAAA-BBBB', 'amount': 2000, 'status': 'FUNDED', 'inChat': ['CREATED'], 'storefrontOrder': false, 'createdAt': '2026-12-20T10:00:00Z'}]},
      _ => <String, dynamic>{},
    };
  }
}

StaffSession _staff(String role, Set<String> perms, {Map<String, Set<String>> previewRoles = const {}}) =>
    StaffSession(id: 'staff', name: 'Staff Person', email: 's@example.com', role: role, permissions: perms, previewRoles: previewRoles);

Future<void> _pump(WidgetTester tester, Widget child, _Api api, StaffSession session) async {
  tester.view.physicalSize = const Size(1500, 5200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [adminApiProvider.overrideWithValue(api), sessionProvider.overrideWith((ref) async => session), adminLiveChangesProvider.overrideWith((ref) => const Stream.empty())],
    child: MaterialApp(localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales, home: Scaffold(body: child)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('figures against the previous period, release times and the biggest funnel drop are worked out from the numbers', () {
    expect(versusPrevious(1200, 1000), ('+20% vs prev.', true));
    expect(versusPrevious(30, 40, lowerIsBetter: true), ('−25% vs prev.', true));
    expect(versusPrevious(5, 0), ('New vs prev.', true));
    expect(versusPrevious(5, null), isNull);
    expect(hoursText(30), '30 h');
    expect(hoursText(0.5), '30 min');
    expect(hoursText(72), '3 days');
    expect(hoursText(null), 'Not tracked yet');
    expect(biggestDrop([('Created', 10), ('Accepted', 8), ('Funded', 4), ('Released', 4)]), 'Biggest drop: Accepted → funded (−50%, 4 deals)');
    expect(biggestDrop([('Created', 0), ('Accepted', 0)]), isNull);
    expect(feedLink({'view': 'transaction', 'target': 'a1'}), '/transactions/a1');
    expect(feedLink({'view': 'team', 'target': null}), isNull);
  });

  test('the exported report carries the period’s KPIs, breakdowns and what is not tracked', () {
    final csv = overviewCsv(_overview(), _insights(), 'Last 7 days');
    expect(csv.split('\n').first, 'Section,Measure,Value,Previous period');
    expect(csv, contains('KPIs,Cleer fees charged (NGN),110,100'));
    expect(csv, contains('Fees and what they cost (NGN),Left for Cleer,56.75'));
    expect(csv, contains('Operations health,Fraud blocked (NGN),Not tracked yet'));
    expect(csv, contains('Daily released / held (NGN),2026-12-21,200 / 100'));
    expect(csv, contains('Top sellers (released NGN),Ada O.,900'));
  });

  testWidgets('overview shows the open-transaction and review tiles, % vs prev., the fees panel and the new panels', (tester) async {
    final api = _Api();
    await _pump(tester, const OverviewPage(), api, _staff('SUPER_ADMIN', {'customers.read', 'kyc.review', 'refund.issue', 'support.reply'}));
    expect(find.text('Open transactions'), findsOneWidget);
    expect(find.text('3 waiting on buyer'), findsOneWidget);
    expect(find.text('Awaiting review'), findsOneWidget);
    expect(find.text('2 ID · 1 business · 4 support'), findsOneWidget);
    expect(find.text('Cleer fees charged'), findsOneWidget);
    expect(find.text('+20% vs prev.'), findsWidgets);
    expect(find.text('30 h'), findsOneWidget);
    expect(find.byKey(const Key('funnel-drop')), findsOneWidget);
    expect(find.text('Released vs held, by day'), findsOneWidget);
    expect(find.text('= Left for Cleer'), findsOneWidget);
    expect(find.textContaining('Fee rule: 2.5% + ₦150'), findsOneWidget);
    for (final k in ['panel-signup', 'panel-deliveries', 'panel-no-nin', 'panel-disputes', 'panel-cities', 'panel-sellers', 'panel-ops']) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
    expect(find.text('NIN not found'), findsOneWidget);
    // Fraud blocked and an unmeasured reply time say so instead of a made-up number.
    expect(find.text('Not tracked yet'), findsNWidgets(2));
    expect(find.text('Export report'), findsOneWidget);
    expect(find.text('Ops Copilot'), findsOneWidget);
    for (final chip in ['Summarise today', 'What should I handle first?', 'Recommend on disputes', 'Any fraud patterns?', 'Draft a reply']) {
      expect(find.text(chip), findsOneWidget);
    }
  });

  testWidgets('live activity filters by kind and a copilot chip asks its question', (tester) async {
    final api = _Api();
    await _pump(tester, const OverviewPage(), api, _staff('SUPPORT_AGENT', {'support.reply', 'customers.read'}));
    expect(find.text('Payment received by card'), findsOneWidget);
    expect(find.text('Customer waiting for a person (WhatsApp)'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Payments'));
    await tester.pumpAndSettle();
    expect(api.calls.any((c) => c.$1 == 'activityFeed' && c.$2['category'] == 'PAYMENTS'), isTrue);
    expect(find.text('Customer waiting for a person (WhatsApp)'), findsNothing);
    await tester.tap(find.text('What should I handle first?'));
    await tester.pumpAndSettle();
    final asked = api.calls.lastWhere((c) => c.$1 == 'avaOperations');
    expect(asked.$2['question'], startsWith('What should I handle first'));
  });

  test('view as role: the session takes the previewed role’s permissions, reads carry it and changes are refused', () async {
    final real = _staff('SUPER_ADMIN', {'kyc.review', 'support.reply'}, previewRoles: {'SUPPORT_AGENT': {'support.reply'}});
    final shown = real.previewAs('SUPPORT_AGENT');
    expect(shown.previewing, isTrue);
    expect(shown.previewOf, 'SUPER_ADMIN');
    expect(shown.can('kyc.review'), isFalse);
    expect(real.previewAs(null), same(real));
    expect(_staff('SUPERVISOR', {}).previewAs('SUPPORT_AGENT').previewing, isFalse);
    final api = AdminApi()..previewRole = 'SUPPORT_AGENT';
    expect(() => api.action('user.freeze', {'userId': 'u'}), throwsA(isA<AdminError>().having((e) => e.code, 'code', 'PREVIEW_READ_ONLY')));
  });

  testWidgets('only a Super admin gets the role switcher and the search box opens results', (tester) async {
    String? went;
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> menu(StaffSession s) async {
      await tester.pumpWidget(ProviderScope(key: UniqueKey(), child: MaterialApp(home: Scaffold(body: SizedBox(width: 232,
        child: AdminSideMenu(items: navItems.where((n) => n.visibleTo(s)).toList(), location: '/overview', session: s, expanded: true, onGo: (p) => went = p))))));
      await tester.pumpAndSettle();
    }
    await menu(_staff('SUPERVISOR', {'customers.read'}));
    expect(find.byKey(const Key('view-as-role')), findsNothing);
    expect(find.text('Sellers & stores'), findsOneWidget);
    expect(find.text('WhatsApp sales'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('global-search')), '0803 555');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    expect(went, '/search?q=0803+555');
    await menu(_staff('SUPER_ADMIN', {'customers.read'}, previewRoles: {'SUPPORT_AGENT': {'support.reply'}}));
    expect(find.byKey(const Key('view-as-role')), findsOneWidget);
  });

  testWidgets('sellers & stores lists stores with suspend or restore, and hides both while previewing', (tester) async {
    await _pump(tester, const StoresPage(), _Api(), _staff('SUPERVISOR', {'customers.read', 'account.actions'}));
    expect(find.text('Ada Gadgets'), findsOneWidget);
    expect(find.text('3 · 40'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Suspend'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Restore'), findsOneWidget);
    final preview = _staff('SUPER_ADMIN', {}, previewRoles: {'SUPERVISOR': {'customers.read', 'account.actions'}}).previewAs('SUPERVISOR');
    await _pump(tester, const StoresPage(), _Api(), preview);
    expect(find.widgetWithText(OutlinedButton, 'Suspend'), findsNothing);
  });

  testWidgets('WhatsApp sales shows the deals and totals', (tester) async {
    await _pump(tester, const WhatsAppSalesPage(), _Api(), _staff('FINANCE_OPS', {'refund.issue'}));
    expect(find.text('WA01-AAAA-BBBB'), findsOneWidget);
    expect(find.text('Made in chat'), findsOneWidget);
    expect(find.text('Deals through WhatsApp'), findsOneWidget);
  });
}
