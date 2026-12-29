import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/disputes_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Api extends AdminApi {
  _Api(this.identity);
  final Map<String, dynamic>? identity;
  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async => {
        'dispute': {
          'id': 'x1', 'agreementId': 'g1', 'raisedById': 'b', 'reason': 'identity_mismatch', 'description': 'The IMEI on the phone is different.',
          'status': 'OPEN', 'stage': 'AWAITING_RESPONSE', 'createdAt': '2026-12-28T09:00:00Z', 'respondBy': '2099-12-30T09:00:00Z',
        },
        'agreement': {'id': 'g1', 'senderId': 'b', 'recipientId': 's', 'amount': 450000, 'status': 'DISPUTED'},
        'evidence': [], 'messages': [], 'deliveryEvents': [], 'chain': null,
        'itemIdentity': identity,
      };
}

void main() {
  Future<void> pump(WidgetTester tester, Map<String, dynamic>? identity) async {
    tester.view.physicalSize = const Size(1280, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        adminApiProvider.overrideWithValue(_Api(identity)),
        sessionProvider.overrideWith((ref) async => StaffSession(id: 'staff', name: 'Staff', email: 'staff@example.com', role: 'SUPPORT', permissions: const {'support.reply'})),
      ],
      child: MaterialApp(localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales, home: const Scaffold(body: DisputeDetailPage(id: 'x1'))),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the IMEI the seller recorded and the buyer’s “doesn’t match” show on the dispute', (tester) async {
    await pump(tester, {'kind': 'IMEI', 'value': '490154203237518', 'value2': '356938035643809', 'enteredAt': '2026-12-20T10:00:00Z', 'buyerCheck': 'MISMATCH'});
    expect(find.textContaining("Not the phone/car the seller listed (IMEI/VIN doesn't match)"), findsWidgets);
    expect(find.text('IMEI (seller)'), findsOneWidget);
    expect(find.textContaining('490154203237518 / 356938035643809'), findsOneWidget);
    expect(find.text("Doesn't match"), findsOneWidget);
  });

  testWidgets('a VIN not yet checked by the buyer', (tester) async {
    await pump(tester, {'kind': 'VIN', 'value': '1HGCM82633A004352', 'enteredAt': '2026-12-20T10:00:00Z', 'buyerCheck': null});
    expect(find.text('VIN (seller)'), findsOneWidget);
    expect(find.text('Not checked yet'), findsOneWidget);
  });

  testWidgets('no number recorded: no IMEI or VIN rows', (tester) async {
    await pump(tester, null);
    expect(find.text('IMEI (seller)'), findsNothing);
    expect(find.text('VIN (seller)'), findsNothing);
    expect(find.text("Buyer's check"), findsNothing);
  });
}
