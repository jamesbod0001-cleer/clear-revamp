import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/stores_page.dart';
import 'package:cleer_admin/ui/pages/team_page.dart';
import 'package:cleer_admin/ui/pages/whatsapp_exceptions_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Api extends AdminApi {
  _Api(this.views, {this.role = 'SUPER_ADMIN'});
  final Map<String, dynamic> views;
  final String role;
  final permissions = const ['refund.issue', 'dispute.decide', 'risk.manage', 'team.manage', 'account.actions', 'support.reply', 'customers.read'];
  final actions = <Map<String, dynamic>>[];
  @override
  Future<ActionResult> action(String action, Map<String, dynamic> payload, {String? reason}) async {
    actions.add({...payload, 'name': action, 'reason': reason});
    return action == 'waCase.decide'
        ? const ActionResult(ok: false, message: 'Requires a second admin. Sent for approval.', pendingApprovalId: 'ap1')
        : const ActionResult(ok: true, message: 'Done');
  }
  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async =>
      view == 'me' ? {'id': 'staff', 'name': 'Staff', 'email': 's@example.com', 'role': role, 'permissions': permissions} : views[view];
}

Future<void> _pump(WidgetTester tester, _Api api, Widget page) async {
  tester.view.physicalSize = const Size(1400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [adminApiProvider.overrideWithValue(api)],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: page),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Fills the audit reason and confirms the action dialog.
Future<void> _confirm(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).last, 'Checked the photos and the chat');
  await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _case({List decisions = const [], Map? dispute}) => {
      'case': {'id': 'WHATSAPP-PROBLEM-d1', 'kind': 'USER_REPORT', 'severity': 'HIGH', 'status': 'OPEN', 'summary': 'Customer reported a problem with this deal in WhatsApp', 'owner': 'Disputes', 'createdAt': '2026-12-21T10:00:00Z'},
      'deal': {'id': 'd1', 'code': 'CLR-7', 'amount': 45000, 'status': 'FUNDED', 'onHold': true},
      'buyer': {'name': 'Tunde A.', 'phone': '+234803•••34'}, 'seller': {'name': 'Amaka E.', 'phone': '+234805•••12'},
      'timeline': [{'step': 'Paid and held by Cleer', 'at': '2026-12-21T09:00:00Z'}],
      'evidence': {'files': 2, 'chatMessages': 14, 'deliveryUpdates': 3, 'lastDelivery': {'type': 'DELIVERED', 'at': '2026-12-21T09:30:00Z'}},
      'dispute': dispute, 'aiSummary': dispute == null ? null : 'DISPUTE_COPILOT', 'decisions': decisions,
    };

void main() {
  testWidgets('the WhatsApp queue lists cases with severity, owner, age and the one-hour target', (tester) async {
    await _pump(tester, _Api({'whatsappExceptions': {'rows': [
      {'id': 'WHATSAPP-PROBLEM-d1', 'kind': 'USER_REPORT', 'severity': 'HIGH', 'owner': 'Disputes', 'ageMinutes': 95, 'late': true, 'summary': 'Customer reported a problem', 'taken': false},
      {'id': 'c2', 'kind': 'PAYOUT_FAILED', 'severity': 'MEDIUM', 'owner': 'Finance', 'ageMinutes': 30, 'late': false, 'summary': 'Payout failed', 'taken': true},
    ], 'late': 1, 'targetHighMinutes': 60}}), const WhatsAppExceptionsPage());
    expect(find.text('WhatsApp sales exceptions'), findsOneWidget);
    expect(find.text('Buyer reported a problem · payout held'), findsOneWidget);
    expect(find.text('Past target'), findsOneWidget);
    expect(find.text('1 h'), findsOneWidget);
    expect(find.text('Finance · taken'), findsOneWidget);
    expect(find.byKey(const Key('openSwitches')), findsOneWidget);
  });

  testWidgets('a money decision is sent for a second approver, with the decision and the deal', (tester) async {
    final api = _Api({'whatsappException': _case(decisions: [
      {'decision': 'REFUND_BUYER', 'action': 'refund.issue', 'label': 'Full refund to buyer'},
      {'decision': 'RELEASE_TO_SELLER', 'action': 'release.unblock', 'label': 'Release to seller'},
    ]), 'myApprovals': []});
    await _pump(tester, api, const WhatsAppCasePage(id: 'WHATSAPP-PROBLEM-d1'));
    expect(find.text('Evidence (personal details hidden)'), findsOneWidget);
    expect(find.textContaining('Tunde A.'), findsOneWidget);
    expect(find.textContaining('No AI summary for this case'), findsOneWidget);
    expect(find.byKey(const Key('askSecondApprover')), findsNothing);
    await tester.tap(find.byKey(const Key('decide-REFUND_BUYER')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('askSecondApprover')));
    await tester.pumpAndSettle();
    await _confirm(tester);
    expect(api.actions.single, {'name': 'waCase.decide', 'reason': 'Checked the photos and the chat', 'caseId': 'WHATSAPP-PROBLEM-d1', 'agreementId': 'd1', 'action': 'refund.issue', 'decision': 'REFUND_BUYER'});
  });

  testWidgets('a pending request says it waits for someone else; an approved one can be carried out', (tester) async {
    final pending = _Api({'whatsappException': _case(decisions: [{'decision': 'REFUND_BUYER', 'action': 'refund.issue', 'label': 'Full refund to buyer'}]),
      'myApprovals': [{'id': 'ap1', 'action': 'waCase.decide', 'status': 'PENDING', 'payload': '{"caseId":"WHATSAPP-PROBLEM-d1"}'}]});
    await _pump(tester, pending, const WhatsAppCasePage(id: 'WHATSAPP-PROBLEM-d1'));
    expect(find.text('Waiting for a second approver. You cannot approve your own money decision.'), findsOneWidget);
    expect(find.byKey(const Key('decide-REFUND_BUYER')), findsNothing);

    final approved = _Api({'whatsappException': _case(), 'myApprovals': [{'id': 'ap1', 'action': 'waCase.decide', 'status': 'APPROVED', 'payload': '{"caseId":"WHATSAPP-PROBLEM-d1"}'}]});
    await _pump(tester, approved, const WhatsAppCasePage(id: 'WHATSAPP-PROBLEM-d1'));
    await tester.tap(find.byKey(const Key('carryOut')));
    await tester.pumpAndSettle();
    expect(approved.actions.first['name'], 'approval.execute');
    expect(approved.actions.first['id'], 'ap1');
  });

  testWidgets('emergency switches: each is changed alone with a reason; others see them read-only', (tester) async {
    final rows = [
      for (final (k, label) in [('AI_REPLIES', 'AI replies (Ava)'), ('CAMPAIGNS', 'Campaign sending'), ('VOICE', 'Voice notes'), ('NEW_PAYMENTS', 'New payments in WhatsApp')])
        {'key': k, 'label': label, 'off': 'Off: …', 'enabled': k != 'VOICE', 'updatedAt': null},
    ];
    final api = _Api({'opsSwitches': {'rows': rows, 'canChange': true}});
    await _pump(tester, api, const EmergencySwitchesPage());
    expect(find.text('Voice notes · Off'), findsOneWidget);
    await tester.tap(find.byKey(const Key('switch-CAMPAIGNS')));
    await tester.pumpAndSettle();
    await _confirm(tester);
    expect(api.actions.single, {'name': 'opsSwitch.set', 'reason': 'Checked the photos and the chat', 'key': 'CAMPAIGNS', 'enabled': false});

    final viewer = _Api({'opsSwitches': {'rows': rows, 'canChange': false}}, role: 'SUPERVISOR');
    await _pump(tester, viewer, const EmergencySwitchesPage());
    expect(find.text('Only a super admin can change these switches.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('switch-CAMPAIGNS')));
    await tester.pumpAndSettle();
    expect(viewer.actions, isEmpty);
  });

  testWidgets('store oversight: pause a boost and end a flagged price drop with a warning', (tester) async {
    final api = _Api({'storeOversight': {
      'boosts': [{'id': 'b1', 'listingTitle': 'Classic white sneakers', 'storeName': 'Amaka’s Kicks', 'amount': 500, 'state': 'LIVE', 'endsAt': '2026-12-24T10:00:00Z'}],
      'drops': [{'listingId': 'l2', 'title': 'PS5 Slim', 'storeName': 'Emeka', 'price': 745000, 'dropPrice': 633250, 'percent': 15, 'endsAt': '2026-12-23T10:00:00Z', 'flag': 'The regular price was raised less than 30 days before this drop, so the discount may not be real.'}],
      'promos': [{'storefrontId': 's1', 'storeName': 'Chioma', 'code': 'SAVE20', 'percent': 20, 'uses': 30, 'usesPerDay': 15, 'live': true, 'flag': 'Used about 15 times a day.'}],
      'flags': [{'kind': 'DROP', 'title': 'Emeka · PS5 Slim', 'detail': 'The regular price was raised less than 30 days before this drop, so the discount may not be real.', 'listingId': 'l2'}],
      'questions': {'total': 12, 'hidden': 1, 'unanswered': 3},
    }, 'stores': {'summary': {}, 'stores': []}});
    await _pump(tester, api, const StoresPage());
    await tester.tap(find.text('Boosts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause boost'));
    await tester.pumpAndSettle();
    await _confirm(tester);
    expect(api.actions.last, {'name': 'boost.pause', 'reason': 'Checked the photos and the chat', 'id': 'b1'});
    await tester.tap(find.text('Needs attention'));
    await tester.pumpAndSettle();
    expect(find.text('Emeka · PS5 Slim'), findsOneWidget);
    await tester.tap(find.text('End drop & warn'));
    await tester.pumpAndSettle();
    await _confirm(tester);
    expect(api.actions.last, {'name': 'priceDrop.end', 'reason': 'Checked the photos and the chat', 'listingId': 'l2', 'warn': true});
    await tester.tap(find.text('Promo codes'));
    await tester.pumpAndSettle();
    expect(find.text('30 · about 15 a day'), findsOneWidget);
    await tester.tap(find.text('Q&A'));
    await tester.pumpAndSettle();
    expect(find.text('12 recent questions'), findsOneWidget);
  });

  testWidgets('the roles table shows what each role may do and what always needs a second admin', (tester) async {
    await _pump(tester, _Api({}), const RolesMatrix(roles: {
      'SUPER_ADMIN': ['customers.read', 'refund.issue', 'team.manage'],
      'SUPPORT_AGENT': ['customers.read'],
    }, secondAdmin: ['waCase.decide', 'debt.writeOff']));
    expect(find.text('Super admin'), findsOneWidget);
    expect(find.text('Support agent'), findsOneWidget);
    expect(find.text('Issue refunds'), findsOneWidget);
    Finder tick(String label) => find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == label);
    expect(tick('Support agent: See customers'), findsOneWidget);
    expect(tick('Support agent: Issue refunds'), findsNothing);
    expect(tick('Super admin: Issue refunds'), findsOneWidget);
    expect(find.text('Decide the money on a WhatsApp sales case'), findsOneWidget);
  });
}
