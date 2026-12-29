import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/transactions_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class DealApi extends AdminApi {
  DealApi({required this.waiting, this.holdReason});
  final bool waiting;
  final String? holdReason;
  final actions = <Map<String, dynamic>>[];
  @override
  Future<ActionResult> action(String action, Map<String, dynamic> payload, {String? reason}) async {
    actions.add({'action': action, 'reason': reason, ...payload});
    return const ActionResult(ok: false, message: 'Sent for approval.', pendingApprovalId: 'ap1');
  }
  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async => {
        'agreement': {
          'id': 'g1', 'shortCode': '28D4-M9JX-EJ9P', 'status': 'PROCESSING_RELEASE', 'amount': 3000, 'currency': 'NGN', 'description': 'spices',
          'createdAt': '2026-12-13T00:55:14Z', 'updatedAt': '2026-12-13T01:31:32Z', 'payoutHold': holdReason != null, 'payoutHoldReason': holdReason,
        },
        'buyer': {'id': 'b', 'name': 'Olabode A.'},
        'seller': {'id': 's', 'name': 'Oluwaseun O.'},
        'history': [], 'chat': [], 'payoutNameCheck': null, 'payoutHeld': null,
        'newBankWait': waiting ? {'until': '2026-12-14T00:54:05Z', 'bank': 'Access Bank', 'last4': '6789'} : null,
      };
}

void main() {
  Future<void> pump(WidgetTester tester, DealApi api, Set<String> permissions) async {
    tester.view.physicalSize = const Size(1280, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        adminApiProvider.overrideWithValue(api),
        sessionProvider.overrideWith((ref) async => StaffSession(id: 'staff', name: 'Staff', email: 'staff@example.com', role: 'FINANCE_OPS', permissions: permissions)),
      ],
      child: MaterialApp(localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales, home: const Scaffold(body: TransactionDetailPage(id: 'g1'))),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('a payout waiting on a new bank account can be released, and the request says a second admin must approve', (tester) async {
    final api = DealApi(waiting: true);
    await pump(tester, api, {'customers.read', 'payout.retry'});
    expect(find.text('End the new-bank wait'), findsOneWidget);
    expect(find.textContaining('Access Bank account ••6789 is new'), findsOneWidget);
    expect(find.textContaining('A second admin must approve.'), findsOneWidget);
    await tester.tap(find.text('End wait'));
    await tester.pumpAndSettle();
    expect(find.text('End the new-bank wait and pay this seller now? A second admin must approve first.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Seller confirmed the account by phone');
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(api.actions.single, {'action': 'payout.releaseNewBankHold', 'reason': 'Seller confirmed the account by phone', 'agreementId': 'g1'});
  });

  testWidgets('no wait, or no payout permission: the action is not offered', (tester) async {
    await pump(tester, DealApi(waiting: false), {'customers.read', 'payout.retry'});
    expect(find.text('End the new-bank wait'), findsNothing);
    await pump(tester, DealApi(waiting: true), {'customers.read'});
    expect(find.text('End the new-bank wait'), findsNothing);
  });

  testWidgets('a payout a safety rule stopped is shown as a safety hold with its reason, not a bank failure', (tester) async {
    await pump(tester, DealApi(waiting: false, holdReason: 'SAFETY_HOLD:SELLER_FROZEN'), {'customers.read'});
    expect(find.textContaining('a safety check stopped it before anything was sent, not the bank (seller frozen)'), findsOneWidget);
  });
}
