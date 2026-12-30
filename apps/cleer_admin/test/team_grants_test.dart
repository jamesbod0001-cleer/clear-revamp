import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/data/staff_rules.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/team_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// The Team page offers only the roles and permissions the signed-in staff member can really give, and the suspend
// and deactivate buttons only on people they outrank, as the server's team view says (each row's `grants`).

const _nothing = {'roles': [], 'permissions': false, 'give': [], 'manage': false};

Map<String, dynamic> _person(String id, String role, Map grants, {String status = 'ACTIVE'}) =>
    {'id': id, 'name': id, 'email': '$id@cleer.test', 'role': role, 'status': status, 'presence': 'OFFLINE', 'shift': '09:00–17:00', 'timeZone': 'Africa/Lagos', 'skills': [], 'grants': grants};

/// Ada is a supervisor given the role-change right by an override: she reaches only roles below her own.
Map<String, dynamic> _teamForAda({List<Map<String, dynamic>>? staff}) => {
      'staff': staff ?? [
        _person('chi', 'SUPPORT_AGENT', {'roles': ['RISK_ANALYST', 'FINANCE_OPS'], 'permissions': true, 'give': ['refund.issue'], 'manage': true}),
        _person('bayo', 'SUPERVISOR', _nothing),
        _person('ada', 'SUPERVISOR', _nothing),
      ],
      'approvals': [], 'roles': {}, 'secondAdmin': [],
      'inviteRoles': ['SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS'],
    };

class _Api extends AdminApi {
  _Api(this.team);
  final Map<String, dynamic> team;
  final actions = <(String, Map<String, dynamic>)>[];
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async => switch (view) {
        'me' => {'id': 'ada', 'name': 'ada', 'email': 'ada@cleer.test', 'role': 'SUPERVISOR', 'permissions': ['team.manage', 'role.change', 'audit.read']},
        'team' => team,
        'myApprovals' => [],
        _ => throw StateError(view),
      };
  @override
  Future<ActionResult> action(String action, Map<String, dynamic> payload, {String? reason}) async {
    actions.add((action, payload));
    return const ActionResult(ok: false, message: 'Requires a second admin. Sent for approval.', pendingApprovalId: 'ap1');
  }
}

Future<void> _pump(WidgetTester tester, _Api api) async {
  tester.view.physicalSize = const Size(1400, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [adminApiProvider.overrideWithValue(api)],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: TeamPage()),
    ),
  ));
  await tester.pumpAndSettle();
}

Finder _item(String role) => find.widgetWithText(DropdownMenuItem<String>, role);

Future<void> _open(WidgetTester tester, String name) async {
  await tester.tap(find.text(name).first);
  await tester.pumpAndSettle();
}

void main() {
  test('grants are read from the server, and anything missing allows nothing', () {
    final g = StaffGrants.of({'roles': ['FINANCE_OPS'], 'permissions': true, 'give': ['refund.issue'], 'manage': true});
    expect(g.roles, ['FINANCE_OPS']);
    expect(g.give, {'refund.issue'});
    expect(g.permissions && g.manage, isTrue);
    for (final raw in [null, 'x', {}]) {
      final none = StaffGrants.of(raw);
      expect([none.roles.isEmpty, none.permissions, none.give.isEmpty, none.manage], [true, false, true, false]);
    }
    expect(roleChoices(['SUPPORT_AGENT', 'RISK_ANALYST', 'SUPER_ADMIN'], ['SUPER_ADMIN'], current: 'SUPPORT_AGENT'), ['SUPPORT_AGENT', 'SUPER_ADMIN']);
  });

  test('a permission the person may not give skips “given” on the chip', () {
    expect(nextPermissionOverride(null, canGive: false), false);
    expect(nextPermissionOverride(false, canGive: false), null);
    expect(nextPermissionOverride(true, canGive: false), false);
  });

  testWidgets('the role list offers only the roles the server allows for this person', (tester) async {
    await _pump(tester, _Api(_teamForAda()));
    await _open(tester, 'chi');
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    for (final role in ['Support agent', 'Risk analyst', 'Finance ops']) {
      expect(_item(role), findsWidgets, reason: role);
    }
    expect(_item('Supervisor'), findsNothing);
    expect(_item('Super admin'), findsNothing);
  });

  testWidgets('a peer’s card has no role, permission, suspend or deactivate controls', (tester) async {
    await _pump(tester, _Api(_teamForAda()));
    await _open(tester, 'bayo');
    final role = tester.widget<DropdownButton<String>>(find.byType(DropdownButton<String>).first);
    expect(role.onChanged, isNull);
    expect(find.text('EXTRA PERMISSIONS'), findsNothing);
    expect(find.text('STOP OR RESTORE ACCESS'), findsNothing);
    expect(find.text('Suspend'), findsNothing);
    expect(find.text('Deactivate'), findsNothing);
  });

  testWidgets('someone below them can be suspended, and a permission they can’t give is only taken away', (tester) async {
    final api = _Api(_teamForAda());
    await _pump(tester, api);
    await _open(tester, 'chi');
    expect(find.text('STOP OR RESTORE ACCESS'), findsOneWidget);
    expect(find.text('Suspend'), findsWidgets);
    // Ada's role holds refund.issue, so it may be given; it does not hold payout.retry, so that one is only taken away.
    await tester.tap(find.widgetWithText(InputChip, 'Retry payouts'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Take “Retry payouts” away from chi?'), findsOneWidget);
  });

  testWidgets('the invite form offers only the roles the server says this person may invite', (tester) async {
    await _pump(tester, _Api(_teamForAda()));
    await tester.tap(find.byKey(const Key('inviteSomeone')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('inviteRole')));
    await tester.pumpAndSettle();
    expect(_item('Supervisor'), findsWidgets);
    expect(_item('Super admin'), findsNothing);
  });

  testWidgets('with nothing to invite as, there is no invite button', (tester) async {
    await _pump(tester, _Api({..._teamForAda(), 'inviteRoles': []}));
    expect(find.byKey(const Key('inviteSomeone')), findsNothing);
  });
}
