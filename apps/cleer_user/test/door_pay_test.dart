import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/door_pay.dart';
import 'package:cleer/ui/payment_links/pay_code/qr_scan_target.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'screenshots/harness.dart';

// Pay on delivery by QR. No server and no payment here: every server answer is a stand-in.

const _id = 'deal-door-1';
const _tall = Size(390, 1400);

DoorPayStatus _status({String state = 'WAITING', bool paid = false, bool chosen = true, bool offered = true, DateTime? until}) =>
    DoorPayStatus.fromJson({
      'offered': offered, 'chosen': chosen, 'state': state, 'paid': paid, 'amount': 25000, 'currency': 'NGN',
      'item': 'Blue Nike trainers', 'riderLinkExpiresAt': until?.toUtc().toIso8601String(),
    });

Agreement _deal({String sender = 'buyer', String recipient = 'seller'}) => Agreement(
      id: _id, shortCode: 'CLR-DPAY', amount: 25000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'Blue Nike trainers', initiatorRole: InitiatorRole.recipient,
      status: AgreementStatus.awaitingFunding, participants: const ['buyer', 'seller'], senderId: sender, recipientId: recipient);

void main() {
  test('paid needs the server’s verified flag and its paid state together', () {
    expect(_status(state: 'PAID', paid: true).paid, isTrue);
    expect(_status(state: 'PAID', paid: false).paid, isFalse);
    expect(_status(state: 'WAITING', paid: true).paid, isFalse);
    expect(DoorPayStatus.fromJson({}).paid, isFalse);
  });

  test('the QR holds the deal’s normal pay link, and scanning it opens that page', () {
    final link = doorPayLink(_id);
    expect(link, '${AppConfig.publicBaseUrl}/agreements/details/$_id?action=pay');
    final hosts = {AppConfig.publicHost};
    expect(qrScanTarget(link, hosts: hosts), '/agreements/details/$_id?action=pay');
    expect(qrScanTarget('${AppConfig.publicBaseUrl}/agreements/details/$_id', hosts: hosts), isNull, reason: 'only the pay link');
    expect(qrScanTarget('${AppConfig.publicBaseUrl}/door/CLR-DPAY/${'a' * 32}', hosts: hosts), '/door/CLR-DPAY/${'a' * 32}');
  });

  testWidgets('seller screen: QR, amount and item, waiting, and the warning; then paid once the server confirms', (tester) async {
    var current = _status();
    await pumpScreen(tester, const DoorPayScreen(agreementId: _id), size: _tall, overrides: [
      doorPayStatusProvider(_id).overrideWith((ref) async => current),
    ]);
    expect(find.text(tr.doorPayTitle), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text(tr.doorPayAmountFor(naira(25000), 'Blue Nike trainers')), findsOneWidget);
    expect(find.text(tr.doorPayWaiting), findsOneWidget);
    expect(find.text(tr.doorPayWarning), findsOneWidget);
    expect(tr.doorPayWarning, 'Don\'t hand over until this screen says paid. Ignore screenshots or transfer alerts.');
    expect(find.text(tr.doorPayPaid), findsNothing);
    expect(find.text(tr.doorPaySendToRider), findsOneWidget);

    // Nothing changes on screen until the server says the bank confirmed it.
    await tester.pump(doorPayPollEvery + const Duration(seconds: 1));
    await settle(tester);
    expect(find.text(tr.doorPayPaid), findsNothing);

    current = _status(state: 'PAID', paid: true);
    await tester.pump(doorPayPollEvery + const Duration(seconds: 1));
    await settle(tester);
    expect(find.text(tr.doorPayPaid), findsOneWidget);
    expect(tr.doorPayPaid, 'Paid and confirmed by the bank. You can hand it over.');
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text(tr.doorPayWaiting), findsNothing);
    expect(find.text(tr.doorPaySendToRider), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a "paid" state without the verified flag still shows waiting', (tester) async {
    await pumpScreen(tester, const DoorPayScreen(agreementId: _id), size: _tall, overrides: [
      doorPayStatusProvider(_id).overrideWith((ref) async => DoorPayStatus.fromJson({'chosen': true, 'state': 'PAID', 'paid': false, 'amount': 25000, 'item': 'Blue Nike trainers'})),
    ]);
    expect(find.text(tr.doorPayPaid), findsNothing);
    expect(find.text(tr.doorPayWarning), findsOneWidget);
  });

  testWidgets('a closed deal shows no QR and says not to hand over', (tester) async {
    await pumpScreen(tester, const DoorPayScreen(agreementId: _id), size: _tall, overrides: [
      doorPayStatusProvider(_id).overrideWith((ref) async => _status(state: 'CLOSED')),
    ]);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text(tr.doorPayClosed), findsOneWidget);
    expect(find.text(tr.doorPayWarning), findsOneWidget);
    expect(find.text(tr.doorPaySendToRider), findsNothing);
  });

  testWidgets('send to rider makes a link and shares it with the item', (tester) async {
    final shared = <String>[];
    var made = 0;
    await pumpScreen(tester, const DoorPayScreen(agreementId: _id), size: _tall, overrides: [
      doorPayStatusProvider(_id).overrideWith((ref) async => _status(until: made > 0 ? DateTime(2026, 12, 30, 15) : null)),
      doorPayRiderLinkProvider.overrideWithValue((id) async {
        made++;
        return 'https://testing.cleerpayments.com/door/CLR-DPAY/${'b' * 32}';
      }),
      doorPayShareProvider.overrideWithValue((context, text) async => shared.add(text)),
    ]);
    await tester.tap(find.byKey(const Key('door-pay-send-rider')));
    await settle(tester);
    expect(made, 1);
    expect(shared, [tr.doorPayRiderShare('Blue Nike trainers', 'https://testing.cleerpayments.com/door/CLR-DPAY/${'b' * 32}')]);
    expect(find.byKey(const Key('door-pay-link-until')), findsOneWidget);
  });

  testWidgets('rider page: waiting shows the QR, amount and warning; paid, expired and closed say so', (tester) async {
    const key = ('CLR-DPAY', 'tok');
    var view = <String, dynamic>{'state': 'WAITING', 'amount': 25000, 'currency': 'NGN', 'item': 'Blue Nike trainers', 'payUrl': doorPayLink(_id), 'expiresAt': '2026-12-30T10:00:00Z'};
    await pumpScreen(tester, const DoorRiderPage(shortCode: 'CLR-DPAY', token: 'tok'), size: _tall, overrides: [
      doorRiderViewProvider(key).overrideWith((ref) async => view),
    ]);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text(tr.doorPayAmountFor(naira(25000), 'Blue Nike trainers')), findsOneWidget);
    expect(find.text(tr.doorPayWaiting), findsOneWidget);
    expect(find.text(tr.doorPayWarning), findsOneWidget);

    view = {'state': 'PAID'};
    await tester.pump(doorPayPollEvery + const Duration(seconds: 1));
    await settle(tester);
    expect(find.text(tr.doorPayPaid), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);

  });

  for (final state in ['EXPIRED', 'CLOSED', 'NOT_FOUND']) {
    testWidgets('rider page: $state says so and shows no QR', (tester) async {
      final text = {'EXPIRED': tr.doorRiderExpired, 'CLOSED': tr.doorRiderClosed, 'NOT_FOUND': tr.doorRiderNotFound}[state]!;
      await pumpScreen(tester, const DoorRiderPage(shortCode: 'CLR-DPAY', token: 'tok'), size: _tall, overrides: [
        doorRiderViewProvider(('CLR-DPAY', 'tok')).overrideWith((ref) async => {'state': state}),
      ]);
      expect(find.text(text), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
    });
  }

  testWidgets('deal page: the buyer chooses to pay at the door; the seller gets the door screen button', (tester) async {
    final choices = <bool>[];
    var chosen = false;
    final overrides = [
      doorPayStatusProvider(_id).overrideWith((ref) async => _status(chosen: chosen)),
      doorPayChooseProvider.overrideWithValue((id, on) async {
        choices.add(on);
        chosen = on;
      }),
    ];
    await pumpScreen(tester, Scaffold(body: DoorPayCard(agreement: _deal(), userId: 'buyer')), overrides: overrides);
    expect(find.text(tr.doorPayCardBuyerTitle), findsOneWidget);
    await tester.tap(find.byKey(const Key('door-pay-choose')));
    await settle(tester);
    expect(choices, [true]);
    expect(find.byKey(const Key('door-pay-buyer-chosen')), findsOneWidget);
    expect(find.text(tr.doorPayCardBuyerChosen), findsOneWidget);

    await pumpScreen(tester, Scaffold(body: DoorPayCard(agreement: _deal(), userId: 'seller')), overrides: overrides);
    expect(find.text(tr.doorPayCardSellerTitle), findsOneWidget);
    expect(find.byKey(const Key('door-pay-open')), findsOneWidget);
  });
}
