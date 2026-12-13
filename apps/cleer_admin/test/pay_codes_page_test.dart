import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/pay_codes_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Api extends AdminApi {
  _Api(this.rows);
  final List<Map<String, dynamic>> rows;
  final actions = <Map<String, dynamic>>[];
  @override
  Future<ActionResult> action(String action, Map<String, dynamic> payload, {String? reason}) async {
    actions.add({'action': action, 'reason': reason, ...payload});
    return const ActionResult(ok: true, message: 'Done');
  }

  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async => view == 'payCodes' ? {'rows': rows} : null;
}

Map<String, dynamic> _row(String id, String title, {String state = 'REVIEW', List<String> reasons = const ['OVER_PHOTO_PRICE'], String? copied, int minutes = 12}) => {
      'id': id, 'title': title, 'amount': 385000, 'payCode': 'IPHO12', 'state': state, 'reasons': reasons,
      'submittedAt': DateTime.now().subtract(Duration(minutes: minutes)).toUtc().toIso8601String(),
      'seller': {'id': 'u1', 'name': 'Tunde’s Gadgets', 'trust': 82, 'completed': 12, 'band': 'EXCELLENT'},
      'proofPhoto': 'storefronts/id/paycode/1.jpg', 'proofCode': 'K7P2', 'proofAt': null, 'photos': ['storefronts/id/listing/1.jpg'],
      'copiedFromLinkId': copied, 'reports': <Map>[], 'reportCount': 0, 'sellerOpenReports': 0, 'price': 'WITHIN',
    };

Future<void> _pump(WidgetTester tester, _Api api) async {
  tester.view.physicalSize = const Size(1280, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [adminApiProvider.overrideWithValue(api)],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: PayCodesPage()),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('waiting time is counted from when the code was sent', () {
    final now = DateTime.utc(2026, 12, 8, 16, 50);
    expect(waitingMinutes('2026-12-08T16:12:00Z', now), 38);
    expect(waitingMinutes(null, now), isNull);
  });

  testWidgets('lists the waiting pay codes with the photo, the checks and the three decisions', (tester) async {
    final api = _Api([
      _row('l1', 'iPhone 12, 128 GB', minutes: 12),
      _row('l2', 'Wireless headphones', reasons: ['COPIED_PHOTOS'], copied: 'l0', state: 'PAUSED', minutes: 26),
    ]);
    await _pump(tester, api);
    expect(find.text('Pay codes to check'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.textContaining('Oldest 26 min'), findsOneWidget);
    expect(find.text('Copy of another listing'), findsOneWidget);
    expect(find.byKey(const ValueKey('pay-code-proof')), findsOneWidget);
    expect(find.text('Code in live photo matches'), findsOneWidget);
    expect(find.text('Within range'), findsOneWidget);
    expect(find.text('Approve · goes live'), findsOneWidget);
    expect(find.text('Ask for new photo'), findsOneWidget);
    expect(find.text('Reject and flag'), findsOneWidget);
  });

  testWidgets('approving asks for a reason and sends the decision with the seller note', (tester) async {
    final api = _Api([_row('l1', 'iPhone 12, 128 GB')]);
    await _pump(tester, api);
    await tester.enterText(find.byKey(const ValueKey('pay-code-note')), 'Looks right');
    await tester.tap(find.text('Approve · goes live'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Photo shows the phone and K7P2');
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(api.actions, [
      {'action': 'payCode.decide', 'reason': 'Photo shows the phone and K7P2', 'linkId': 'l1', 'decision': 'APPROVE', 'note': 'Looks right'},
    ]);
  });

  testWidgets('says when nothing is waiting', (tester) async {
    await _pump(tester, _Api([]));
    expect(find.text('No pay codes are waiting.'), findsOneWidget);
    expect(find.text('Approve · goes live'), findsNothing);
  });
}
