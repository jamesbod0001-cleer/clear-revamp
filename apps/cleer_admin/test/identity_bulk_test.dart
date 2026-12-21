import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/integrity_page.dart';
import 'package:cleer_admin/ui/pages/verification_page.dart';
import 'package:cleer_admin/ui/widgets/bulk_select.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Api extends AdminApi {
  _Api(this.views);
  final Map<String, dynamic> views;
  final actions = <Map<String, dynamic>>[];
  @override
  Future<ActionResult> action(String action, Map<String, dynamic> payload, {String? reason}) async {
    actions.add({'name': action, 'reason': reason, 'payload': payload});
    return const ActionResult(ok: true, message: 'Done');
  }

  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async => views[view];
}

Map<String, dynamic> _check(String id) => {'id': id, 'userId': 'u-$id', 'ninLast4': '1234', 'status': 'MANUAL_REVIEW', 'failureReason': 'FACE_MATCH_REVIEW', 'adultVerified': true, 'createdAt': '2026-12-01T10:00:00Z'};
Map<String, dynamic> _account(String id, {String tier = 'PHONE'}) => {'id': id, 'name': 'Customer $id', 'phone': '+234803•••01', 'tier': tier, 'status': 'ACTIVE', 'createdAt': '2025-01-01T10:00:00Z'};

Future<void> _pump(WidgetTester tester, _Api api, Widget page, {Set<String> permissions = const {'kyc.review', 'account.actions'}}) async {
  tester.view.physicalSize = const Size(1400, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      adminApiProvider.overrideWithValue(api),
      sessionProvider.overrideWith((ref) async => StaffSession(id: 'staff', name: 'Staff', email: 'staff@example.com', role: 'RISK_ANALYST', permissions: permissions)),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: page),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester, String reason) async {
  await tester.enterText(find.byType(TextField).last, reason);
  await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
  await tester.pumpAndSettle();
}

void main() {
  test('a selection never grows past the cap, and select-all takes the first cases only', () {
    var s = <String>{};
    for (var i = 0; i < 30; i++) {
      s = toggleSelected(s, 'c$i');
    }
    expect(s.length, bulkLimit);
    expect(s.contains('c29'), isFalse);
    expect(toggleSelected(s, 'c0').contains('c0'), isFalse);
    final ids = [for (var i = 0; i < 30; i++) 'c$i'];
    expect(toggleAll({}, ids), ids.take(bulkLimit).toSet());
    expect(toggleAll(ids.take(bulkLimit).toSet(), ids), isEmpty);
    expect(stillListed({'a', 'gone'}, ['a', 'b']), {'a'});
  });

  testWidgets('ID checks can be chosen and rejected together, with one reason', (tester) async {
    final api = _Api({'kycQueue': {'identity': [_check('v1'), _check('v2'), _check('v3')], 'business': [], 'locked': []}});
    await _pump(tester, api, const VerificationPage());
    final reject = find.widgetWithText(FilledButton, 'Reject 0 chosen');
    expect(tester.widget<FilledButton>(reject).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('select-v1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('select-v3')));
    await tester.pumpAndSettle();
    expect(find.text('2 chosen'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Reject 2 chosen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reject 2 ID checks?'), findsOneWidget);
    await _confirm(tester, 'Blurry selfies, all three tried again');
    expect(api.actions, [
      {'name': 'identity.bulk', 'reason': 'Blurry selfies, all three tried again', 'payload': {'action': 'kyc.reject', 'ids': ['v1', 'v3']}},
    ]);
  });

  testWidgets('locked customers can be unlocked together; the request names every one', (tester) async {
    final api = _Api({'kycQueue': {'identity': [], 'business': [], 'locked': [
      {'userId': 'u1', 'lockedAt': '2026-12-01T10:00:00Z', 'user': {'name': 'A.'}},
      {'userId': 'u2', 'lockedAt': '2026-12-01T10:00:00Z', 'user': {'name': 'B.'}},
    ]}});
    await _pump(tester, api, const VerificationPage());
    await tester.tap(find.text('Select all').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock 2 chosen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('A second admin must approve'), findsOneWidget);
    await _confirm(tester, 'Provider outage locked them');
    expect(api.actions.single['payload'], {'action': 'identity.unlock', 'ids': ['u1', 'u2']});
  });

  testWidgets('integrity page: freezes the chosen accounts on a shared phone and asks legacy accounts to verify', (tester) async {
    final api = _Api({'integrityCases': {
      'limit': 25,
      'devices': [{'ref': '8F2A11C0', 'unverified': 1, 'frozen': 0, 'accounts': [_account('a'), _account('b', tier: 'NIN')]}],
      'legacy': {'total': 3, 'dormant': 2, 'restricted': 0, 'accounts': [_account('x'), _account('y'), _account('z')]},
    }});
    await _pump(tester, api, const IntegrityPage());
    expect(find.text('Phone 8F2A11C0'), findsOneWidget);
    expect(find.text('1 without a verified ID'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('select-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Freeze 1 chosen'));
    await tester.pumpAndSettle();
    await _confirm(tester, 'Burner cluster, same name');
    expect(api.actions.last['name'], 'identity.bulk');
    expect(api.actions.last['payload'], {'action': 'user.freeze', 'ids': ['a']});

    await tester.tap(find.text('Select all').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Ask 3 to verify ID'));
    await tester.pumpAndSettle();
    await _confirm(tester, 'Legacy accounts before the NIN rule');
    expect(api.actions.length, 2);
    expect(api.actions.last['payload'], {'action': 'identity.askReverify', 'ids': ['x', 'y', 'z']});
  });

  testWidgets('staff who cannot freeze accounts see why, and get no tick boxes on shared phones', (tester) async {
    final api = _Api({'integrityCases': {
      'devices': [{'ref': '8F2A11C0', 'unverified': 0, 'frozen': 0, 'accounts': [_account('a'), _account('b')]}],
      'legacy': {'total': 0, 'dormant': 0, 'restricted': 0, 'accounts': []},
    }});
    await _pump(tester, api, const IntegrityPage(), permissions: {'kyc.review'});
    expect(find.text('Freezing needs the account actions permission.'), findsOneWidget);
    expect(find.byKey(const ValueKey('select-a')), findsNothing);
    expect(find.text('Every account has a verified ID.'), findsOneWidget);
  });
}
