import 'package:cleer_core/models/agreement/agreement_enums.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

Future<void> openSheet(WidgetTester tester, Future<String?> Function(Map<String, dynamic>) onAssign) async {
  await pumpScreen(tester, Scaffold(body: Builder(builder: (c) => FilledButton(
    onPressed: () => showModalBottomSheet(context: c, isScrollControlled: true, builder: (_) => SingleChildScrollView(child: AssignRiderSheet(onAssign: onAssign))),
    child: const Text('open sheet')))), size: const Size(390, 2400));
  await tester.tap(find.text('open sheet'));
  await tester.pumpAndSettle();
}

void main() {
  test('rider fee category round-trips without breaking agreement lists or checkout', () {
    final category = AgreementCategory.fromId('RIDER_DELIVERY');
    expect(category, AgreementCategory.riderDelivery);
    expect(category.id, 'RIDER_DELIVERY');
    expect(category.isService, isTrue);
  });
  test('courier quotes keep the server signature so booking can send it back', () {
    final q = CourierQuote.fromJson({'provider': 'mock', 'serviceName': 'Bike', 'price': 3100, 'quoteId': 'q1', 'quoteToken': 'body.sig'});
    expect(q.quoteToken, 'body.sig');
  });
  test('rider payment parses only well-formed server data', () {
    final p = RiderPayment.fromJson({'id': 'ride-fee-s', 'amount': 2500, 'status': 'AWAITING_FUNDING'})!;
    expect(p.amount, 2500.0);
    expect(p.awaitingFunding, isTrue);
    expect(RiderPayment.fromJson(null), isNull);
    expect(RiderPayment.fromJson({'id': 'x', 'amount': '2500', 'status': 'FUNDED'}), isNull);
  });

  testWidgets('a Cleer-paid rider needs a fee of at least ₦100 and explicit acceptance', (tester) async {
    Map<String, dynamic>? sent;
    await openSheet(tester, (p) async { sent = p; return null; });
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Musa Bello');
    await tester.enterText(fields.at(1), '803 555 1234');
    await tester.enterText(find.byKey(const ValueKey('rider-pickup')), '12 Allen Avenue, Ikeja');
    await tester.enterText(find.byKey(const ValueKey('rider-dropoff')), '5 Bode Thomas Street, Surulere');
    await tester.ensureVisible(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.byType(Switch)); // rider is paid directly by default: opt into paying through Cleer
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('rider-fee')), '50');
    await tester.pump();
    final submit = find.widgetWithText(FilledButton, 'Send rider link');
    expect(tester.widget<FilledButton>(submit).onPressed, isNull, reason: 'below minimum');
    await tester.enterText(find.byKey(const ValueKey('rider-fee')), '2500');
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed, isNull, reason: 'not accepted yet');
    await tester.ensureVisible(find.byKey(const ValueKey('rider-fee-accept')));
    await tester.pump();
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('rider-fee-accept')), matching: find.byType(Checkbox)));
    await tester.pump();
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(sent, isNotNull);
    expect(find.byType(AssignRiderSheet), findsNothing);
    expect(sent!['feeAmount'], 2500.0);
    expect(sent!['acceptFee'], isTrue);
    expect(sent!['phone'], '8035551234');
    expect(sent!['pickup'], {'name': '12 Allen Avenue, Ikeja', 'address': '12 Allen Avenue, Ikeja'});
  });

  testWidgets('the buyer already paid for delivery: the rider is paid from it, capped at it, and the seller pays nothing', (tester) async {
    Map<String, dynamic>? sent;
    await pumpScreen(tester, Scaffold(body: Builder(builder: (c) => FilledButton(
      onPressed: () => showModalBottomSheet(context: c, isScrollControlled: true, builder: (_) => SingleChildScrollView(child: AssignRiderSheet(onAssign: (p) async { sent = p; return null; }, heldDelivery: 3000))),
      child: const Text('open sheet')))), size: const Size(390, 2400));
    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
    expect(find.textContaining('The buyer paid ₦3,000 for delivery. Your rider is paid from it'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue, reason: 'paying through Cleer is already on');
    expect(find.text('₦3,500'), findsNothing, reason: 'no amount above what the buyer paid is offered');
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Musa Bello');
    await tester.enterText(fields.at(1), '803 555 1234');
    await tester.enterText(find.byKey(const ValueKey('rider-pickup')), '12 Allen Avenue, Ikeja');
    await tester.enterText(find.byKey(const ValueKey('rider-dropoff')), '5 Bode Thomas Street, Surulere');
    await tester.enterText(find.byKey(const ValueKey('rider-fee')), '3500');
    await tester.pump();
    final submit = find.widgetWithText(FilledButton, 'Send rider link');
    expect(tester.widget<FilledButton>(submit).onPressed, isNull, reason: 'more than the buyer paid');
    await tester.enterText(find.byKey(const ValueKey('rider-fee')), '2500');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('rider-fee-accept')));
    await tester.pump();
    expect(find.textContaining('from the delivery money the buyer paid'), findsOneWidget);
    await snap(tester, 'rider-from-held');
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('rider-fee-accept')), matching: find.byType(Checkbox)));
    await tester.pump();
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(sent?['feeAmount'], 2500);
    expect(RiderPayment.fromJson({'id': 'ride-fee-s', 'amount': 2500, 'status': 'FUNDED', 'fromHeld': true})!.fromHeld, isTrue);
  });

  testWidgets('paying the rider directly sends no fee', (tester) async {
    Map<String, dynamic>? sent;
    await openSheet(tester, (p) async { sent = p; return null; });
    await tester.enterText(find.byType(TextField).at(0), 'Musa Bello');
    await tester.enterText(find.byType(TextField).at(1), '8035551234');
    await tester.pump();
    expect(find.byKey(const ValueKey('rider-fee-accept')), findsNothing, reason: 'paying the rider directly is the default');
    final submit = find.widgetWithText(FilledButton, 'Send rider link');
    expect(tester.widget<FilledButton>(submit).onPressed, isNull, reason: 'the rider needs to know where to collect');
    await tester.enterText(find.byKey(const ValueKey('rider-pickup')), 'Balogun Market, gate 2');
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed, isNull, reason: 'and where to deliver, when Cleer does not hold the buyer’s address');
    await tester.enterText(find.byKey(const ValueKey('rider-dropoff')), '5 Bode Thomas Street, Surulere');
    await tester.enterText(find.byKey(const ValueKey('rider-drop-landmark')), 'blue gate');
    await tester.pump();
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(sent!.containsKey('feeAmount'), isFalse);
    expect(sent!['dropoff'], {'name': '5 Bode Thomas Street, Surulere', 'address': '5 Bode Thomas Street, Surulere', 'landmark': 'blue gate'});
  });

  testWidgets('when SMS fails the requester can copy the rider link', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await pumpScreen(tester, Scaffold(body: Builder(builder: (c) => FilledButton(onPressed: () => showRiderLinkDialog(c, 'https://rider.example/#tok', smsFailed: true), child: const Text('open')))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('couldn’t text the rider'), findsOneWidget);
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(copied, 'https://rider.example/#tok');
  });
}
