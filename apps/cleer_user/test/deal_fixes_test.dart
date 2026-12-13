import 'dart:async';
import 'dart:convert';

import 'package:amplify_flutter/amplify_flutter.dart' show APICategory, GraphQLOperation, GraphQLRequest;
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart' show banksProvider, receiptProvider;
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/accept_agreement_screen.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/steps/success_step.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/agreement_details_screen.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/awaiting_response_card.dart';
import 'package:cleer/ui/agreements/agreements/state/agreements_state.dart';
import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/agreements/agreements/widgets/agreement_search_field.dart';
import 'package:cleer/ui/agreements/agreements/widgets/agreements_screen.dart';
import 'package:cleer/ui/agreements/bank_account/bank_account_deal_screen.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/agreement_created_step.dart' show agreementShareText;
import 'package:cleer/ui/disputes/widgets/dispute_screen.dart';
import 'package:cleer/ui/home/home/view_model/notification_permission_view_model.dart';
import 'package:cleer/ui/home/home/widgets/home_screen.dart';
import 'package:cleer/ui/home/home/widgets/needs_action_copy.dart';
import 'package:cleer/ui/statements/statement_screens.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations_en.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider, amplifyAPIProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/data/nigerian_banks.dart' show NgBank;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' show ProviderScope;
import 'package:result_dart/result_dart.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

const me = 'guest';
const tolu = User(id: 's9', identityId: 's9', phoneNumber: '+2348035551009', firstName: 'Tolu', lastName: 'Ade', flutterwaveCustomerId: '');

Agreement deal({
  String id = 'd1',
  AgreementStatus status = AgreementStatus.inProgress,
  AgreementCategory category = AgreementCategory.physicalGoods,
  bool iAmBuyer = true,
  bool iMadeIt = true,
  DisbursementType disbursement = DisbursementType.oneTime,
  String? milestoneStatus,
  String? milestoneName,
  PhysicalDeliveryContextStatus? delivery = PhysicalDeliveryContextStatus.awaitingPackaging,
  List<String>? participants,
  double? deliveryFee,
  String? deliveryChoice,
  Map<String, dynamic>? summary,
  String goodsDestination = 'withinNigeria',
}) {
  final buyer = iAmBuyer ? SampleData.guestUser : tolu, seller = iAmBuyer ? tolu : SampleData.guestUser;
  final initiator = iMadeIt ? SampleData.guestUser : tolu;
  return Agreement(
    id: id, shortCode: 'ABCD-EFGH-JKLM', amount: 50000, currency: 'NGN', disbursementType: disbursement, category: category,
    description: 'Wig', initiatorRole: initiator.id == buyer.id ? InitiatorRole.sender : InitiatorRole.recipient, status: status,
    initiator: initiator, sender: buyer, recipient: seller, senderId: buyer.id, recipientId: seller.id, initiatorId: initiator.id,
    senderName: buyer.fullName, recipientName: seller.fullName,
    participants: participants ?? [buyer.id, seller.id], activeMilestoneStatus: milestoneStatus, activeMilestoneName: milestoneName,
    physicalDeliveryContext: category == AgreementCategory.physicalGoods && delivery != null ? PhysicalDeliveryContext(status: delivery) : null,
    deliveryFee: deliveryFee, deliveryChoice: deliveryChoice, deliveryChoiceSummary: summary, goodsDestination: goodsDestination,
    createdAt: DateTime(2026, 12, 1),
  );
}

class _NoNudge extends NotificationPermissionViewModel {
  @override
  Future<bool> checkAndShowNudge() async => false;
}

class _Growth extends Fake implements GrowthRepository {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return Success({'ok': true, 'declined': true});
  }
}

class _Profile extends UserProfile {
  @override
  FutureOr<User?> build() => SampleData.guestUser;
}

class _Preview extends AcceptAgreementViewModel {
  _Preview(this.value);
  final AcceptAgreementState value;
  @override
  FutureOr<AcceptAgreementState> build(String shortCode) => value;
}

class _Details extends AgreementDetails {
  _Details(this.value);
  final Agreement value;
  @override
  FutureOr<Agreement> build(String id) => value;
}

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

class _NoDispute extends AgreementDisputeCase {
  @override
  Future<DisputeView> build(String agreementId) async => const DisputeView();
}

/// Records what the bank-account screen sends, then fails like a dropped connection (the screen shows the error).
class _Api extends Fake implements APICategory {
  Map<String, dynamic>? sent;
  @override
  GraphQLOperation<T> mutate<T>({required GraphQLRequest<T> request}) {
    sent = jsonDecode(request.variables['input'] as String) as Map<String, dynamic>;
    throw Exception('offline');
  }
}

Future<void> pumpHome(WidgetTester tester, List<Agreement> needs) => pumpScreen(tester, const HomeScreen(), size: const Size(390, 1900), overrides: [
      ...guestOverrides,
      notificationPermissionViewModelProvider.overrideWith(_NoNudge.new),
      needsActionAgreementsProvider.overrideWith((ref) => needs),
    ]);

void main() {
  group('1 · Home “Needs your action” says each person’s own step', () {
    testWidgets('a seller who must send, and a buyer with a stage to approve', (tester) async {
      await pumpHome(tester, [
        deal(iAmBuyer: false, iMadeIt: false),
        deal(id: 'd2', category: AgreementCategory.servicesWork, disbursement: DisbursementType.milestones, milestoneStatus: 'READY_FOR_RELEASE', milestoneName: 'Stage 2'),
      ]);
      await snap(tester, 'home_needs_action_send_approve');
      expect(find.text('Send item to Tolu'), findsOneWidget);
      expect(find.text('Approve Stage 2'), findsOneWidget);
      expect(find.textContaining('requested ₦'), findsNothing);
      expect(find.textContaining('to lock it in'), findsNothing);
    });

    testWidgets('a seller invited to a buyer’s offer, and a buyer checking delivery details', (tester) async {
      await pumpHome(tester, [
        deal(status: AgreementStatus.awaitingRecipient, iAmBuyer: false, iMadeIt: false, delivery: null),
        deal(id: 'd2', delivery: PhysicalDeliveryContextStatus.awaitingBuyerAcknowledgement),
      ]);
      expect(find.text('Accept Tolu’s offer'), findsOneWidget);
      expect(find.text('Check the delivery details from Tolu'), findsOneWidget);
    });

    test('every listed case has its own words', () {
      String head(Agreement a) => needsActionCopy(a, me).$1;
      expect(head(deal(status: AgreementStatus.awaitingFunding, iMadeIt: false)), 'Tolu Ade requested ₦50,000');
      expect(needsActionCopy(deal(status: AgreementStatus.awaitingFunding, iMadeIt: false), me).$2, 'Pay for “Wig” to lock it in');
      expect(head(deal(status: AgreementStatus.awaitingFunding)), 'Pay ₦50,000 to Tolu Ade');
      // On a shared phone with amounts hidden, the line still says what to do, without the figure.
      expect(needsActionCopy(deal(status: AgreementStatus.awaitingFunding), me, hideAmounts: true).$1, 'Pay ₦ •••• to Tolu Ade');
      expect(head(deal(status: AgreementStatus.readyForRelease)), 'Tolu Ade delivered your Wig');
      expect(head(deal(category: AgreementCategory.servicesWork, iAmBuyer: false, iMadeIt: false)), 'Do the work for Tolu');
      expect(head(deal(category: AgreementCategory.servicesWork, disbursement: DisbursementType.milestones, iAmBuyer: false, milestoneStatus: 'IN_PROGRESS', milestoneName: 'Design')),
          'Finish Design for Tolu');
    });
  });

  group('2 + 3 · Declining asks first, is recorded on the server and goes home', () {
    AgreementPreview preview(InitiatorRole role, AgreementStatus status) => AgreementPreview(
        shortCode: 'ABCD-EFGH-JKLM', amount: 20000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
        category: AgreementCategory.physicalGoods, description: 'Shoes', initiatorRole: role, status: status,
        initiator: const UserPreview(id: 'b1', firstName: 'Ada', lastName: 'Obi'));

    Future<_Growth> open(WidgetTester tester, AgreementPreview p) async {
      final growth = _Growth();
      await pumpScreen(tester, const AcceptAgreementScreen(shortCode: 'ABCD-EFGH-JKLM'), size: const Size(390, 1800), overrides: [
        ...guestOverrides,
        userProfileProvider.overrideWith(_Profile.new),
        growthRepositoryProvider.overrideWithValue(growth),
        acceptAgreementViewModelProvider('ABCD-EFGH-JKLM').overrideWith(() => _Preview(AcceptAgreementState(agreementPreview: p))),
      ], extraRoutes: [GoRoute(path: '/home', builder: (_, __) => const Scaffold(body: Text('HOME')))]);
      return growth;
    }

    testWidgets('a seller declines a buyer’s offer, with a reason', (tester) async {
      final growth = await open(tester, preview(InitiatorRole.sender, AgreementStatus.awaitingRecipient));
      await tester.scrollUntilVisible(find.text('Decline'), 300, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Decline'));
      await tester.pumpAndSettle();
      expect(find.text('Decline this offer?'), findsOneWidget);
      expect(find.text('Ada will be told you said no. No money has moved.'), findsOneWidget);
      await snap(tester, 'decline_offer_sheet');
      // Keep it: nothing is sent.
      await tester.tap(find.text('Keep it'));
      await tester.pumpAndSettle();
      expect(growth.calls, isEmpty);
      await tester.tap(find.text('Decline'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Sold already');
      await tester.tap(find.text('Decline offer'));
      await tester.pumpAndSettle();
      expect(growth.calls.single.$1, 'declineInvitation');
      expect(growth.calls.single.$2, {'shortCode': 'ABCD-EFGH-JKLM', 'reason': 'Sold already'});
      expect(find.text('HOME'), findsOneWidget);
      expect(find.text('Declined. Ada has been told.'), findsOneWidget);
    });

    testWidgets('a buyer declines a seller’s request without joining it', (tester) async {
      final growth = await open(tester, preview(InitiatorRole.recipient, AgreementStatus.awaitingFunding));
      await tester.scrollUntilVisible(find.text('Decline'), 300, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Decline'));
      await tester.pumpAndSettle();
      expect(find.text('Decline this request?'), findsOneWidget);
      await tester.tap(find.text('Decline request'));
      await tester.pumpAndSettle();
      expect(growth.calls.map((c) => c.$1), ['declineInvitation']);
      expect(find.text('HOME'), findsOneWidget);
    });
  });

  group('6 · After accepting, the words are for the person reading them', () {
    testWidgets('a buyer who accepted a request is told to pay, with a pay button', (tester) async {
      final a = deal(status: AgreementStatus.awaitingFunding, iMadeIt: false, delivery: null);
      await pumpScreen(tester, const Scaffold(body: SuccessStep(shortCode: 'ABCD-EFGH-JKLM')), overrides: [
        ...guestOverrides,
        acceptAgreementViewModelProvider('ABCD-EFGH-JKLM').overrideWith(() => _Preview(AcceptAgreementState(
            agreementPreview: const AgreementPreview(shortCode: 'ABCD-EFGH-JKLM', amount: 50000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
                category: AgreementCategory.physicalGoods, description: 'Wig', initiatorRole: InitiatorRole.recipient, status: AgreementStatus.awaitingFunding),
            agreement: a, currentStep: AcceptAgreementStep.success))),
      ]);
      await snap(tester, 'accepted_buyer_pay');
      expect(find.textContaining('The buyer has been notified'), findsNothing);
      expect(find.textContaining('Now pay'), findsOneWidget);
      expect(find.textContaining('Pay ₦'), findsOneWidget);
    });

    test('a seller who accepted a buyer’s offer is told the buyer will pay', () {
      final (title, body, payNow) = acceptedCopy(deal(status: AgreementStatus.awaitingFunding, iAmBuyer: false, iMadeIt: false), AppLocalizationsEn());
      expect(title, 'Offer accepted');
      expect(body, startsWith('Tolu has been told to pay ₦50,000'));
      expect(payNow, isFalse);
    });
  });

  test('7 · the shared message fits the deal type', () {
    final a = deal(status: AgreementStatus.awaitingRecipient);
    // A short description is the item, so the seller sees what is being bought; a long one keeps the plain message.
    expect(agreementShareText(AgreementType.send, a.copyWith(description: 'iPhone 13 Pro 128GB')),
        allOf(contains('buy iPhone 13 Pro 128GB for ₦'), contains(a.shareLink), isNot(contains('deposit the funds'))));
    expect(agreementShareText(AgreementType.send, a.copyWith(description: 'iPhone 13 Pro 128GB'), shopReply: true),
        allOf(startsWith('Great, I’ll take iPhone 13 Pro 128GB at ₦'), contains(a.shareLink)));
    expect(agreementShareText(AgreementType.send, a.copyWith(description: 'x' * 150)), allOf(contains('payment to you'), isNot(contains('deposit the funds'))));
    expect(agreementShareText(AgreementType.request, a), contains('pay through Cleer'));
  });

  testWidgets('4 · a bank-account deal says what happens next, lets you pick service, and never says “payment”', (tester) async {
    final api = _Api();
    await pumpScreen(tester, const BankAccountDealScreen(initialAmount: '5000', initialDescription: 'Logo design'), size: const Size(390, 1400), overrides: [
      growthRepositoryProvider.overrideWithValue(_Lookup()),
      amplifyAPIProvider.overrideWithValue(api),
      banksProvider.overrideWith((ref) async => const [NgBank('GTBank', 'Guaranty Trust Bank', 'Commercial', '058')]),
    ]);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '0123456789');
    await tester.tap(find.text('Select Bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guaranty Trust Bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select a bank to look up the account name.'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue to review'));
    await tester.pumpAndSettle();
    expect(find.text('Continue to payment'), findsNothing);
    expect(find.textContaining('You pay only after they accept'), findsOneWidget);
    await tester.tap(find.text('Service'));
    await tester.pumpAndSettle();
    expect(find.textContaining('confirm the work is done'), findsOneWidget);
    await snap(tester, 'bank_deal_review');
    await tester.tap(find.text('Create deal and get link'));
    await tester.pumpAndSettle();
    expect((api.sent!['agreement'] as Map)['category'], 'service_work');
  });

  group('5 · receipts only when money was paid; Declined in words', () {
    final cancelled = deal(status: AgreementStatus.rejected, delivery: null);
    List overrides(double paid) => [
          ...guestOverrides,
          userProfileProvider.overrideWith(_Profile.new),
          agreementDetailsProvider('d1').overrideWith(() => _Details(cancelled)),
          cancelOptionsProvider('d1').overrideWith((ref) async => CancelOptions({'status': 'REJECTED', 'isBuyer': true, 'paid': paid})),
        ];
    testWidgets('unpaid: no receipt', (tester) async {
      await pumpScreen(tester, AgreementDetailsScreen(agreementId: 'd1', initialAgreement: cancelled), size: const Size(390, 2200), overrides: [...overrides(0)]);
      expect(find.text('Receipt'), findsNothing);
    });
    testWidgets('paid then declined: receipt, labelled Declined', (tester) async {
      await pumpScreen(tester, AgreementDetailsScreen(agreementId: 'd1', initialAgreement: cancelled), size: const Size(390, 2200), overrides: [...overrides(50000)]);
      expect(find.text('Receipt'), findsOneWidget);
    });
    testWidgets('the receipt names a rejected deal “Declined”', (tester) async {
      await pumpScreen(tester, const ReceiptScreen(agreementId: 'd1', counterpartyName: 'Tolu Ade'), overrides: [
        ...guestOverrides,
        receiptProvider('d1').overrideWith((ref) async => {'code': 'ABCD', 'item': 'Wig', 'amount': 50000, 'direction': 'OUT', 'status': 'REJECTED', 'total': 50000, 'refunds': []}),
      ]);
      expect(find.text('Declined'), findsWidgets);
      expect(find.text('REJECTED'), findsNothing);
    });
  });

  group('8 · the next step names the real way it is delivered', () {
    Future<void> openPaid(WidgetTester tester, Agreement a, Shipment? s) => pumpScreen(tester, AgreementDetailsScreen(agreementId: a.id!, initialAgreement: a),
        size: const Size(390, 2400), overrides: [
          ...guestOverrides,
          userProfileProvider.overrideWith(_Profile.new),
          agreementDetailsProvider(a.id!).overrideWith(() => _Details(a)),
          agreementDeliveryProvider(a.id!).overrideWith(() => _Delivery(DeliveryState(shipment: s))),
          cancelOptionsProvider(a.id!).overrideWith((ref) async => CancelOptions({'status': 'IN_PROGRESS', 'isBuyer': true, 'paid': 50000})),
        ]);

    testWidgets('a booked meetup is “meet to collect”, never “on its way”', (tester) async {
      final a = deal(status: AgreementStatus.inProgress);
      await openPaid(tester, a, Shipment(id: 's', agreementId: 'd1', method: DeliveryMethod.meetup, status: ShipmentStatus.booked,
          meetupPlace: const Place(name: 'Ikeja City Mall', kind: 'MALL'), meetupAt: DateTime(2026, 12, 5, 16)));
      await snap(tester, 'next_step_meetup');
      expect(find.text('Meet Tolu to collect it'), findsOneWidget);
      expect(find.text('Your item is on its way'), findsNothing);
      expect(find.text('Track delivery'), findsNothing);
      expect(find.text('Meet and hand it over'), findsOneWidget);
    });

    testWidgets('the timeline only says what is true now: who sends it, and who it waits on', (tester) async {
      // Paid, nothing sent yet: the step names the seller, not "On its way", and nobody is "waited on" to confirm.
      await openPaid(tester, deal(status: AgreementStatus.inProgress), null);
      expect(find.text('Tolu sends the item'), findsOneWidget);
      expect(find.text('On its way'), findsNothing);
      expect(find.text('Waiting on you'), findsNothing, reason: 'the item has not arrived: there is nothing to confirm yet');
    });

    testWidgets('once the item is with the buyer, the confirm step waits on them', (tester) async {
      await openPaid(tester, deal(status: AgreementStatus.readyForRelease), Shipment(id: 's', agreementId: 'd1', method: DeliveryMethod.courier, status: ShipmentStatus.delivered, provider: 'fez'));
      expect(find.text('Waiting on you'), findsOneWidget);
    });

    testWidgets('“Paid to” shows the seller’s bank to the buyer, with only the last four digits', (tester) async {
      await openPaid(tester, deal(status: AgreementStatus.inProgress).copyWith(payeeBankName: 'Access Bank', payeeAccountName: 'Ada Okafor', payeeLast4: '6789'), null);
      expect(find.text('Access Bank · Ada Okafor'), findsOneWidget);
      expect(find.text('••••6789'), findsOneWidget);
    });

    testWidgets('“Paid to” says so when the seller has not added a bank, instead of staying blank', (tester) async {
      await openPaid(tester, deal(status: AgreementStatus.inProgress), null);
      expect(find.text('The seller hasn’t added their bank yet'), findsOneWidget);
    });

    test('a seller’s “send it” words follow how the buyer paid for delivery', () {
      String body(Agreement a) => nextSellerSendBody(a, 'Ada');
      expect(body(deal(iAmBuyer: false, deliveryFee: 3000, deliveryChoice: 'SELF', summary: {'kind': 'SELF', 'fee': 3000})), contains('your own rider'));
      expect(body(deal(iAmBuyer: false, deliveryFee: 40000, deliveryChoice: 'COURIER', goodsDestination: 'shippedAbroad', summary: {'kind': 'COURIER', 'enteredBySeller': true, 'fee': 40000})),
          contains('shipping price you entered'));
      expect(body(deal(iAmBuyer: false, deliveryFee: 3000, deliveryChoice: 'COURIER', summary: {'kind': 'COURIER', 'enteredBySeller': false, 'fee': 3000})), contains('Book the courier now'));
      expect(body(deal(iAmBuyer: false, deliveryChoice: 'SELF')), isNot(contains('courier')));
    });
  });

  group('9 · dispute reasons fit the deal and the side', () {
    Future<void> openDispute(WidgetTester tester, Agreement a) => pumpScreen(tester, DisputeScreen(agreementId: a.id!), size: const Size(390, 1400), overrides: [
          ...guestOverrides,
          userProfileProvider.overrideWith(_Profile.new),
          agreementDetailsProvider(a.id!).overrideWith(() => _Details(a)),
          agreementDisputeCaseProvider(a.id!).overrideWith(_NoDispute.new),
        ]);
    testWidgets('a service buyer is never offered “item not received”', (tester) async {
      await openDispute(tester, deal(category: AgreementCategory.servicesWork));
      expect(find.text('Work not completed'), findsOneWidget);
      expect(find.textContaining('not received'), findsNothing);
      expect(find.text('Arrived damaged'), findsNothing);
    });
    testWidgets('a goods seller is never offered “work not completed”', (tester) async {
      await openDispute(tester, deal(iAmBuyer: false, iMadeIt: false));
      expect(find.text('Work not completed'), findsNothing);
      expect(find.text('Buyer won’t confirm'), findsOneWidget);
      expect(find.text('Not as described'), findsNothing);
    });
  });

  group('10 + 11 · the agreements list shows its filter and one search box', () {
    testWidgets('Awaiting others from Home shows as a chip that clears; Completed has one search box', (tester) async {
      await pumpScreen(tester, const AgreementsScreen(), size: const Size(390, 1400), overrides: [...guestOverrides]);
      final container = ProviderScope.containerOf(tester.element(find.byType(AgreementsScreen)));
      container.read(agreementsViewModelProvider.notifier).openWithFilter(OngoingAgreementFilter.awaitingOtherParty);
      await settle(tester);
      expect(find.byKey(const ValueKey('activeFilterChip')), findsOneWidget);
      expect(find.textContaining('Awaiting others'), findsOneWidget);
      await snap(tester, 'agreements_awaiting_chip');
      await tester.tap(find.byKey(const ValueKey('activeFilterChip')));
      await settle(tester);
      expect(container.read(agreementsViewModelProvider).ongoingFilter, OngoingAgreementFilter.all);
      expect(find.byKey(const ValueKey('activeFilterChip')), findsNothing);
      await tester.tap(find.text('Completed'));
      await settle(tester);
      expect(find.byType(AgreementSearchField), findsOneWidget);
    });
  });

  group('12 · one waiting card, one link, only for the person who shares it', () {
    testWidgets('a buyer waiting on a seller who hasn’t opened the offer: one card, copy confirms', (tester) async {
      final a = deal(status: AgreementStatus.awaitingRecipient, participants: const ['guest'], delivery: null);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      await pumpScreen(tester, AgreementDetailsScreen(agreementId: 'd1', initialAgreement: a), size: const Size(390, 2400), overrides: [
        ...guestOverrides,
        userProfileProvider.overrideWith(_Profile.new),
        agreementDetailsProvider('d1').overrideWith(() => _Details(a)),
        cancelOptionsProvider('d1').overrideWith((ref) async => CancelOptions({'status': 'AWAITING_RECIPIENT', 'isBuyer': true, 'paid': 0, 'canCancelNow': true})),
      ]);
      await snap(tester, 'waiting_one_card');
      // One waiting card (the timeline's own step line aside).
      expect(find.byType(AwaitingResponseCard), findsOneWidget);
      expect(find.descendant(of: find.byType(AwaitingResponseCard), matching: find.text('Waiting for Tolu to accept')), findsOneWidget);
      expect(find.text('Waiting for the seller to accept'), findsNothing);
      expect(find.text('Waiting for acceptance'), findsNothing);
      expect(find.text('Copy link'), findsOneWidget);
      expect(find.text('Copy'), findsNothing);
      await tester.tap(find.text('Copy link'));
      await tester.pump();
      expect(copied, a.shareLink);
      expect(find.text('Link copied'), findsOneWidget);
    });

    testWidgets('a buyer of a seller’s request has no link to share', (tester) async {
      final a = deal(status: AgreementStatus.awaitingFunding, iAmBuyer: false, iMadeIt: true, delivery: null);
      await pumpScreen(tester, AgreementDetailsScreen(agreementId: 'd1', initialAgreement: a), size: const Size(390, 2400), overrides: [
        ...guestOverrides,
        userProfileProvider.overrideWith(_Profile.new),
        agreementDetailsProvider('d1').overrideWith(() => _Details(a)),
        cancelOptionsProvider('d1').overrideWith((ref) async => CancelOptions({'status': 'AWAITING_FUNDING', 'isBuyer': false, 'paid': 0})),
      ]);
      // The seller made the request and Tolu (the buyer) already joined: waiting to be paid, nothing to share.
      expect(find.text('Waiting for Tolu to pay'), findsOneWidget);
      expect(find.text('Copy link'), findsNothing);
    });
  });
}

class _Lookup extends Fake implements GrowthRepository {
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async =>
      Success({'ownAccount': false, 'accountName': 'ADA OBI', 'alert': 'NONE'});
}
