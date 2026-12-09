import 'dart:async';

import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/accept_agreement_screen.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/steps/agreement_details_step.dart' show canProposePrice;
import 'package:cleer/ui/agreements/create_agreement/models/create_agreement_prefill.dart';
import 'package:cleer/ui/storefront/widgets/product_requests.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/price_proposal_card.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:result_dart/result_dart.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

// Find a product → ask the shop first → a deal the shop can trust. These check the pieces a shop and a buyer see.

AgreementPreview _locked({required InitiatorRole role, required bool verified}) => AgreementPreview(
      shortCode: 'K7P2QX',
      amount: 0,
      currency: 'NGN',
      disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods,
      description: '',
      initiatorRole: role,
      status: AgreementStatus.awaitingRecipient,
      initiator: const UserPreview(id: 'u1', firstName: 'Tunde', lastName: 'B.'),
      amountRange: '₦440k–₦450k',
      lockedToMasked: '+234 803 ••• 1234',
      initiatorTrust: 92,
      initiatorCompleted: 34,
      initiatorVerified: verified,
    );

class _Locked extends AcceptAgreementViewModel {
  _Locked(this.preview);
  final AgreementPreview preview;
  @override
  FutureOr<AcceptAgreementState> build(String shortCode) => AcceptAgreementState(agreementPreview: preview);
}

Future<void> _openLink(WidgetTester tester, AgreementPreview preview) async {
  await pumpScreen(
    tester,
    const AcceptAgreementScreen(shortCode: 'K7P2QX', action: null),
    size: const Size(390, 1400),
    overrides: [...guestOverrides, acceptAgreementViewModelProvider('K7P2QX').overrideWith(() => _Locked(preview))],
  );
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  group('the first message to a shop', () {
    test('is a plain question naming the item, the area and the buyer, with no link', () {
      final m = askShopMessage(item: 'iPhone 13 Pro 128GB fairly used', area: 'Ikeja', firstName: 'Tunde');
      expect(m, 'Hello, I found your shop on Google Maps. Do you have iPhone 13 Pro 128GB fairly used? How much is it? I’m in Ikeja. – Tunde');
      expect(m, isNot(contains('http')));
    });

    test('leaves out an unknown area or name', () {
      expect(askShopMessage(item: 'Rice 50kg'), 'Hello, I found your shop on Google Maps. Do you have Rice 50kg? How much is it?');
      expect(remindShopMessage('Rice 50kg'), 'Hello again, just checking: do you have Rice 50kg?');
    });
  });

  group('the pre-filled deal', () {
    test('takes only a real item and a +234 number from the link', () {
      const ok = CreateAgreementPrefill(item: '  iPhone   13  ', phone: '+2348021234567');
      expect(ok.cleanItem, 'iPhone 13');
      expect(ok.cleanPhone, '+2348021234567');
      const bad = CreateAgreementPrefill(item: 'x', phone: '08021234567');
      expect(bad.cleanItem, isNull);
      expect(bad.cleanPhone, isNull);
      expect(CreateAgreementPrefill(item: 'a' * 300).cleanItem!.length, 100);
    });
  });

  group('the link a shop opens, before the code', () {
    testWidgets('shows a verified buyer, how the shop gets paid and the one rule, but not the item or price', (tester) async {
      await _openLink(tester, _locked(role: InitiatorRole.sender, verified: true));
      expect(find.textContaining('ID verified'), findsOneWidget);
      // The page header has its own tick; the buyer's name adds one more.
      expect(find.byIcon(PhosphorIconsFill.sealCheck), findsNWidgets(2));
      // One card of three short lines: who pays first, how the shop is paid, and the rule that spots a fake.
      final steps = find.byKey(const ValueKey('seller-steps'));
      expect(steps, findsOneWidget);
      expect(find.descendant(of: steps, matching: find.text('The buyer pays through Cleer first.')), findsOneWidget);
      expect(find.descendant(of: steps, matching: find.text('You deliver. Cleer pays your bank account.')), findsOneWidget);
      expect(find.descendant(of: steps, matching: find.text('Free to join. Cleer never asks you to pay to receive money.')), findsOneWidget);
      expect(find.text('Text me a code to see the deal'), findsOneWidget);
      // Sec-Locked-Link: one sentence, naming the number by its last four digits only.
      expect(find.text('This link is locked to the phone number ending 1234. Only that phone can open the deal.'), findsOneWidget);
      expect(find.textContaining('iPhone'), findsNothing);
      // Short to read: the old two cards ("How you get paid" and "Sell on Cleer") are gone.
      expect(find.text('How you get paid'), findsNothing);
      expect(find.text('Sell on Cleer'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('gives no tick to a buyer who has not proved who they are', (tester) async {
      await _openLink(tester, _locked(role: InitiatorRole.sender, verified: false));
      expect(find.textContaining('ID verified'), findsNothing);
      expect(find.byIcon(PhosphorIconsFill.sealCheck), findsOneWidget);
    });

    testWidgets('a buyer opening a seller’s request is not shown the seller’s steps', (tester) async {
      await _openLink(tester, _locked(role: InitiatorRole.recipient, verified: true));
      expect(find.byKey(const ValueKey('seller-steps')), findsNothing);
      expect(find.text('The buyer pays through Cleer first.'), findsNothing);
    });
  });

  group('a different price', () {
    AgreementPreview open({double? deliveryFee, InitiatorRole role = InitiatorRole.sender, bool invitee = true}) => AgreementPreview(
          shortCode: 'K7P2QX', amount: 450000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
          category: AgreementCategory.physicalGoods, description: 'iPhone 13', initiatorRole: role,
          status: AgreementStatus.awaitingRecipient, isInvitee: invitee, deliveryFee: deliveryFee);
    test('the invited, signed-in shop can propose on a one-payment offer with no delivery price', () {
      expect(canProposePrice(open(), signedIn: true), isTrue);
      expect(canProposePrice(open(), signedIn: false), isFalse);
      expect(canProposePrice(open(invitee: false), signedIn: true), isFalse);
      expect(canProposePrice(open(deliveryFee: 3000), signedIn: true), isFalse);
      expect(canProposePrice(open(role: InitiatorRole.recipient), signedIn: true), isFalse, reason: 'a buyer opening a seller’s request pays, not proposes');
    });
  });

  group('Wanted offers', () {
    test('a request reads its offers and says how many are waiting', () {
      final r = ProductRequestView.fromJson({
        'id': 'r1', 'item': 'iPhone 13', 'wanted': true, 'sellersTold': 4, 'shops': [],
        'offers': [
          {'id': 'o1', 'storeName': 'Kemi gadgets', 'handle': 'kemi', 'price': 430000, 'state': 'OPEN', 'sellerCompleted': 12},
          {'id': 'o2', 'storeName': 'Ola phones', 'handle': 'ola', 'price': 440000, 'state': 'DECLINED'},
        ],
      });
      expect(r.offers.length, 2);
      expect(r.summary, '1 offer from Cleer shops');
      final none = ProductRequestView.fromJson({'id': 'r2', 'item': 'Rice', 'wanted': true, 'sellersTold': 3, 'shops': [], 'offers': []});
      expect(none.summary, 'Posted to 3 Cleer shops near you · no offers yet');
    });
  });

  testWidgets('the buyer sees the shop’s price and agrees or keeps theirs', (tester) async {
    final repo = _Repo();
    final a = Agreement(
      id: 'deal', shortCode: 'ABCD-EFGH-JKLM', amount: 450000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'iPhone 13', initiatorRole: InitiatorRole.sender,
      status: AgreementStatus.awaitingRecipient, initiator: SampleData.guestUser, sender: SampleData.guestUser,
      senderId: SampleData.guestUser.id, initiatorId: SampleData.guestUser.id, participants: [SampleData.guestUser.id],
      createdAt: DateTime(2026, 12, 5),
    );
    await pumpScreen(tester, Scaffold(body: PriceProposalCard(agreement: a, proposed: 480000, note: 'New stock', sellerName: 'Kemi')),
        size: const Size(390, 700), overrides: [growthRepositoryProvider.overrideWithValue(repo)]);
    await tester.pumpAndSettle();
    expect(find.text('Kemi asked for a different price'), findsOneWidget);
    expect(find.text('“New stock”'), findsOneWidget);
    expect(find.text('Agree to ₦480,000'), findsOneWidget);
    expect(find.text('Keep ₦450,000'), findsOneWidget);
    await tester.tap(find.text('Agree to ₦480,000'));
    await tester.pumpAndSettle();
    expect(repo.calls.single.$1, 'answerPriceProposal');
    expect(repo.calls.single.$2, {'agreementId': 'deal', 'agree': true});
  });
}

class _Repo extends Fake implements GrowthRepository {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return const Success({'ok': true});
  }
}
