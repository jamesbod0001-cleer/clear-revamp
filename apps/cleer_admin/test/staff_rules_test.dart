import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/data/staff_rules.dart';
import 'package:cleer_admin/ui/pages/access_security_page.dart';
import 'package:cleer_admin/ui/pages/transactions_page.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

StaffSession staff(String role, Set<String> permissions) => StaffSession(id: 'staff', name: 'Staff', email: 'staff@example.com', role: role, permissions: permissions);

class FakeAdminApi extends AdminApi {
  FakeAdminApi(this.requests);
  final List<Map<String, dynamic>> requests;
  final actions = <(String, Map<String, dynamic>)>[];
  @override Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async {
    if (view == 'myAccess') return {'requestable': [], 'grants': [], 'requests': [], 'policy': {}, 'currentIp': null};
    if (view == 'myApprovals') return requests;
    throw StateError(view);
  }
  @override Future<ActionResult> action(String action, Map<String, dynamic> payload, {String? reason}) async {
    actions.add((action, payload));
    return const ActionResult(ok: true, message: 'Refund started');
  }
}

void main() {
  test('extra permissions are read from the JSON text the server stores', () {
    expect(permissionOverridesOf('{"refund.issue":true,"kyc.review":false}'), {'refund.issue': true, 'kyc.review': false});
    expect(permissionOverridesOf({'data.export': false}), {'data.export': false});
    expect(permissionOverridesOf(null), isEmpty);
    expect(permissionOverridesOf('not json'), isEmpty);
  });

  test('a chip moves from following the role, to given, to taken away, and back', () {
    expect(nextPermissionOverride(null), true);
    expect(nextPermissionOverride(true), false);
    expect(nextPermissionOverride(false), null);
    expect(permissionOverrideAsk(false, 'Issue refunds', 'Ada'), 'Take “Issue refunds” away from Ada?');
    expect(permissionOverrideAsk(null, 'Issue refunds', 'Ada'), 'Let “Issue refunds” follow Ada’s role again?');
  });

  test('account controls open for staff who may act on accounts, and other staff land on the customer page', () {
    final supervisor = staff('SUPERVISOR', {'customers.read', 'account.actions', 'team.manage'});
    final finance = staff('FINANCE_OPS', {'customers.read', 'refund.issue', 'payout.retry'});
    final risk = staff('RISK_ANALYST', {'risk.manage', 'account.actions'});
    // The side menu hides "Risk & links" from a supervisor, but the controls page under it must still open.
    expect(redirectFor(supervisor, '/risk/user/u1', menuAllows: false), isNull);
    expect(redirectFor(risk, '/risk/user/u1', menuAllows: true), isNull);
    expect(redirectFor(finance, '/risk/user/u1', menuAllows: false), '/customers/u1');
    expect(redirectFor(staff('X', {}), '/risk/user/u1', menuAllows: false), '/overview');
    expect(redirectFor(supervisor, '/risk', menuAllows: false), '/overview');
    expect(redirectFor(finance, '/transactions/a1', menuAllows: true), isNull);
    expect(redirectFor(finance, '/access', menuAllows: null), isNull);
  });

  test('only a refused action counts as a stopped attempt', () {
    expect(isRefusedAction('denied:refund.issue'), isTrue);
    expect(isRefusedAction('attempt:refund.issue'), isFalse);
    expect(isStartedAction('attempt:refund.issue'), isTrue);
    expect(isRefusedAction('refund.issue'), isFalse);
  });

  test('an approved request can be carried out until it expires', () {
    final now = DateTime.utc(2026, 12, 2, 12);
    expect(canCarryOut({'status': 'APPROVED', 'action': 'refund.issue', 'expiresAt': '2026-12-02T13:00:00Z'}, now: now), isTrue);
    expect(canCarryOut({'status': 'APPROVED', 'action': 'refund.issue', 'expiresAt': '2026-12-02T11:00:00Z'}, now: now), isFalse);
    expect(canCarryOut({'status': 'EXPIRED', 'action': 'refund.issue'}, now: now), isFalse);
    expect(canCarryOut({'status': 'PENDING', 'action': 'refund.issue'}, now: now), isFalse);
    expect(canCarryOut({'status': 'APPROVED', 'action': 'access.grant'}, now: now), isFalse);
  });

  test('a held payout can move to any saved account except the one it is set to', () {
    final held = {'accounts': [{'bank': 'GTBank', 'bankCode': '058', 'last4': '4471', 'current': true}, {'bank': 'Access', 'bankCode': '044', 'last4': '2210', 'current': false}]};
    expect(otherPayoutAccounts(held).map((o) => o['last4']), ['2210']);
    expect(otherPayoutAccounts(null), isEmpty);
  });

  testWidgets('a finance member can carry out an approved request from My access & security', (tester) async {
    tester.view.physicalSize = const Size(1440, 1200); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final later = DateTime.now().add(const Duration(hours: 2)).toUtc().toIso8601String();
    final api = FakeAdminApi([
      {'id': 'ap1', 'action': 'refund.issue', 'reason': 'Seller never shipped', 'status': 'APPROVED', 'createdAt': '2026-12-02T09:00:00Z', 'expiresAt': later},
      {'id': 'ap2', 'action': 'fee.waive', 'reason': 'Agreed with seller', 'status': 'EXPIRED', 'createdAt': '2026-11-30T09:00:00Z', 'expiresAt': '2026-12-01T09:00:00Z'},
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [adminApiProvider.overrideWithValue(api), sessionProvider.overrideWith((ref) async => staff('FINANCE_OPS', {'customers.read', 'refund.issue', 'payout.retry', 'access.request'}))],
      child: MaterialApp(localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales, home: const Scaffold(body: AccessSecurityPage())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Your requests'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Carry out'), findsOneWidget);
    expect(find.text('Expired'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Carry out'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Approved by the supervisor');
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(api.actions.single.$1, 'approval.execute');
    expect(api.actions.single.$2, {'id': 'ap1'});
    expect(tester.takeException(), isNull);
  });
}
