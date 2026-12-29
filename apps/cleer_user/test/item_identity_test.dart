// A phone's IMEI or a car's VIN on a deal: the seller's optional box (phones, tablets and cars only), the plain
// messages for a number typed wrong, what the buyer sees before paying, the handover check, and "Doesn't match"
// opening the report form with its own reason.
import 'dart:async';

import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/additional_details_step.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity_widgets.dart';
import 'package:cleer/ui/disputes/widgets/dispute_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

const imei = '490154203237518';
const vin = '1HGCM82633A004352';
const tolu = User(id: 's9', identityId: 's9', phoneNumber: '+2348035551009', firstName: 'Tolu', lastName: 'Ade', flutterwaveCustomerId: '');

Agreement deal({String description = 'iPhone 13 Pro', bool iAmBuyer = true, AgreementStatus status = AgreementStatus.awaitingFunding, AgreementCategory category = AgreementCategory.physicalGoods}) {
  final buyer = iAmBuyer ? SampleData.guestUser : tolu, seller = iAmBuyer ? tolu : SampleData.guestUser;
  return Agreement(
    id: 'd1', shortCode: 'ABCD-EFGH-JKLM', amount: 450000, currency: 'NGN', disbursementType: DisbursementType.oneTime, category: category,
    description: description, initiatorRole: InitiatorRole.recipient, status: status,
    initiator: seller, sender: buyer, recipient: seller, senderId: buyer.id, recipientId: seller.id, initiatorId: seller.id,
    senderName: buyer.fullName, recipientName: seller.fullName, participants: [buyer.id, seller.id], createdAt: DateTime(2026, 12, 1),
  );
}

class _Profile extends UserProfile {
  @override
  FutureOr<User?> build() => SampleData.guestUser;
}

class _Details extends AgreementDetails {
  _Details(this.value);
  final Agreement value;
  @override
  FutureOr<Agreement> build(String id) => value;
}

class _NoDispute extends AgreementDisputeCase {
  @override
  Future<DisputeView> build(String agreementId) async => const DisputeView();
}

class _Seller extends CreateAgreementViewModel {
  _Seller(this.description);
  final String description;
  @override
  FutureOr<CreateAgreementState> build(AgreementType type) {
    final base = super.build(type) as CreateAgreementState;
    return base.copyWith(
      currentStep: CreateAgreementStep.additionalDetails,
      formData: base.formData.copyWith(amount: '450000', category: AgreementCategory.physicalGoods, disbursementType: DisbursementType.oneTime, description: description),
    );
  }
}

/// Stands in for the server's clientWrite itemIdentity actions and records what was sent.
class _Server {
  _Server(this.reply);
  Map<String, dynamic> reply;
  final calls = <(String, Map<String, dynamic>)>[];
  Future<Map<String, dynamic>> call(String action, Map<String, dynamic> input) async {
    calls.add((action, input));
    if (action == 'answerItemIdentity') {
      reply = {...reply, 'identity': {...(reply['identity'] as Map), 'buyerCheck': input['matches'] == true ? 'MATCHES' : 'MISMATCH'}, 'canAnswer': true};
    }
    return reply;
  }
}

Map<String, dynamic> recorded({String kind = 'IMEI', String value = imei, String? value2, bool canEdit = false, bool canAnswer = false, String? buyerCheck}) =>
    {'identity': {'kind': kind, 'value': value, 'value2': value2, 'buyerCheck': buyerCheck}, 'canEdit': canEdit, 'canAnswer': canAnswer};

void main() {
  group('the format rules', () {
    test('IMEI: 15 digits and a good Luhn check digit; spaces and dashes are fine', () {
      expect(luhnValid(imei), isTrue);
      expect(cleanImei('49-015420-323751-8'), imei);
      expect(cleanImei('4901 5420 3237 518'), imei);
      expect(cleanImei('490154203237519'), isNull);
      expect(cleanImei('49015420323751'), isNull);
      expect(itemIdentityError(ItemIdentityKind.imei, '12345'), 'An IMEI is 15 digits. Dial *#06# on the phone to see it.');
      expect(itemIdentityError(ItemIdentityKind.imei, ''), isNull, reason: 'it is optional');
      expect(itemIdentityError(ItemIdentityKind.imei, imei), isNull);
    });
    test('VIN: 17 letters and numbers, no I, O or Q, made capitals', () {
      expect(cleanVin('1hgcm82633a004352'), vin);
      expect(cleanVin('1HGCM82633A00435O'), isNull);
      expect(cleanVin('1HGCM82633A00435'), isNull);
      expect(itemIdentityError(ItemIdentityKind.vin, 'ABC'), "A VIN is 17 letters and numbers. It's on the dashboard by the windscreen and on the car papers.");
    });
    test('only phones, tablets and cars get a box; accessories and services do not', () {
      ItemIdentityKind? k(String d, [AgreementCategory c = AgreementCategory.physicalGoods]) => itemIdentityKindFor(category: c, description: d);
      expect(k('iPhone 13 Pro, 256GB'), ItemIdentityKind.imei);
      expect(k('Samsung Galaxy S23'), ItemIdentityKind.imei);
      expect(k('iPad Air tablet'), ItemIdentityKind.imei);
      expect(k('Toyota Camry 2015'), ItemIdentityKind.vin);
      expect(k('Used car, Lagos cleared'), ItemIdentityKind.vin);
      expect(k('iPhone charger'), isNull);
      expect(k('Car seat cover'), isNull);
      expect(k('Headphones'), isNull);
      expect(k('Wig'), isNull);
      expect(k('Phone repair', AgreementCategory.servicesWork), isNull);
    });
  });

  test('the invited buyer’s preview names the recorded number, and says nothing when there is none', () {
    AgreementPreview p({String? kind, String? value, String? value2}) => AgreementPreview(shortCode: 'X', amount: 1, currency: 'NGN', description: 'iPhone', category: AgreementCategory.physicalGoods, disbursementType: DisbursementType.oneTime, initiatorRole: InitiatorRole.recipient, status: AgreementStatus.awaitingRecipient,
        itemIdKind: kind, itemIdValue: value, itemIdValue2: value2);
    expect(previewIdentityLine(p(kind: 'IMEI', value: imei)), "The seller says this phone's IMEI is $imei");
    expect(previewIdentityLine(p(kind: 'VIN', value: vin)), "The seller says this car's VIN is $vin");
    expect(previewIdentityLine(p()), isNull);
  });

  group('the seller’s box when making a deal', () {
    Future<void> pumpDetails(WidgetTester tester, AgreementType type, String description) => pumpScreen(
          tester,
          Scaffold(body: SafeArea(child: AdditionalDetailsStep(type: type))),
          size: const Size(390, 2600),
          overrides: [...guestOverrides, createAgreementViewModelProvider(type).overrideWith(() => _Seller(description))],
        );

    testWidgets('a seller’s phone deal shows the optional IMEI box and the nudge', (tester) async {
      await pumpDetails(tester, AgreementType.request, 'iPhone 13 Pro');
      expect(find.byKey(const ValueKey('item-id-field')), findsOneWidget);
      expect(find.text('IMEI (dial *#06# on the phone)'), findsOneWidget);
      expect(find.text("Adding it protects you if the buyer says it's a different phone."), findsOneWidget);
      expect(find.text('Optional'), findsWidgets);
    });

    testWidgets('a seller’s car deal shows the VIN box', (tester) async {
      await pumpDetails(tester, AgreementType.request, 'Toyota Corolla 2012');
      expect(find.text('VIN'), findsOneWidget);
      expect(find.byKey(const ValueKey('item-id-field-2')), findsNothing);
    });

    testWidgets('no box for anything else', (tester) async {
      await pumpDetails(tester, AgreementType.request, 'Wig');
      expect(find.byKey(const ValueKey('item-id-field')), findsNothing);
    });

    testWidgets('no box for the buyer', (tester) async {
      await pumpDetails(tester, AgreementType.send, 'iPhone 13 Pro');
      expect(find.byKey(const ValueKey('item-id-field')), findsNothing);
    });

    testWidgets('a wrong IMEI shows the plain message and holds the form; a good one is kept for the deal', (tester) async {
      await pumpDetails(tester, AgreementType.request, 'iPhone 13 Pro');
      final container = ProviderScope.containerOf(tester.element(find.byType(AdditionalDetailsStep)));
      CreateAgreementFormData form() => container.read(createAgreementViewModelProvider(AgreementType.request)).value!.formData;
      final box = find.descendant(of: find.byKey(const ValueKey('item-id-field')), matching: find.byType(TextField));
      await tester.enterText(box, '490154203237519');
      await tester.pump();
      expect(find.text('An IMEI is 15 digits. Dial *#06# on the phone to see it.'), findsOneWidget);
      expect(formItemIdentityOk(form()), isFalse);
      await tester.enterText(box, '4901 5420 3237 518');
      await tester.pump();
      expect(find.text('An IMEI is 15 digits. Dial *#06# on the phone to see it.'), findsNothing);
      expect(form().itemIdentity, '4901 5420 3237 518');
      expect(formItemIdentityOk(form()), isTrue);
    });

    testWidgets('a short VIN shows its message once the person leaves the box', (tester) async {
      await pumpScreen(tester, Scaffold(body: Column(children: [
        ItemIdentityFields(kind: ItemIdentityKind.vin, onChanged: (_, _) {}),
        const TextField(key: ValueKey('other')),
      ])));
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('item-id-field')), matching: find.byType(TextField)), 'ABC123');
      await tester.pump();
      expect(find.textContaining('A VIN is 17 letters and numbers'), findsNothing, reason: 'still typing');
      await tester.tap(find.byKey(const ValueKey('other')));
      await tester.pump();
      expect(find.text("A VIN is 17 letters and numbers. It's on the dashboard by the windscreen and on the car papers."), findsOneWidget);
    });
  });

  group('on the deal', () {
    Future<_Server> pumpCard(WidgetTester tester, Agreement a, Map<String, dynamic> reply, {List<GoRoute> routes = const []}) async {
      final server = _Server(reply);
      await pumpScreen(tester, Scaffold(body: ListView(children: [ItemIdentityCard(agreement: a, userId: SampleData.guestUser.id)])), size: const Size(390, 1200), overrides: [
        ...guestOverrides,
        itemIdentityCallProvider.overrideWithValue(server.call),
        itemIdentityProvider(a.id!).overrideWith((ref) async => ItemIdentityView.fromJson(await server.call('itemIdentity', {'agreementId': a.id}))),
      ], extraRoutes: routes);
      return server;
    }

    testWidgets('the buyer sees the seller’s IMEI before paying, with no check buttons yet', (tester) async {
      await pumpCard(tester, deal(), recorded());
      expect(find.text("The seller says this phone's IMEI is $imei"), findsOneWidget);
      expect(find.text('When you get it, check the number matches before you release the money.'), findsOneWidget);
      expect(find.byKey(const ValueKey('item-id-matches')), findsNothing);
    });

    testWidgets('the seller of an unpaid phone deal with no IMEI is offered to add one', (tester) async {
      await pumpCard(tester, deal(iAmBuyer: false), {'identity': null, 'canEdit': true, 'canAnswer': false});
      expect(find.byKey(const ValueKey('item-id-add')), findsOneWidget);
      expect(find.text("Adding it protects you if the buyer says it's a different phone."), findsOneWidget);
    });

    testWidgets('the seller adds the IMEI from the deal page before payment', (tester) async {
      final server = await pumpCard(tester, deal(iAmBuyer: false), {'identity': null, 'canEdit': true, 'canAnswer': false});
      await tester.tap(find.byKey(const ValueKey('item-id-add')));
      await settle(tester);
      final save = find.byKey(const ValueKey('item-id-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull, reason: 'nothing typed yet');
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('item-id-field')), matching: find.byType(TextField)), '490154203237518');
      await tester.pump();
      await tester.tap(save);
      await settle(tester);
      expect(server.calls.where((c) => c.$1 == 'setItemIdentity').single.$2, {'agreementId': 'd1', 'kind': 'IMEI', 'value': imei});
    });

    testWidgets('the seller of a paid deal sees it locked, and the buyer’s answer once given', (tester) async {
      await pumpCard(tester, deal(iAmBuyer: false, status: AgreementStatus.readyForRelease), recorded(buyerCheck: 'MISMATCH'));
      expect(find.text('You added this phone\'s IMEI: $imei'), findsOneWidget);
      expect(find.byKey(const ValueKey('item-id-edit')), findsNothing);
      expect(find.text("The buyer checked it: it doesn't match."), findsOneWidget);
    });

    testWidgets('no IMEI or VIN: the buyer sees nothing', (tester) async {
      await pumpCard(tester, deal(), {'identity': null, 'canEdit': false, 'canAnswer': false});
      expect(find.byKey(const ValueKey('item-id-card')), findsNothing);
    });

    testWidgets('a deal that is not a phone or car: the seller sees nothing either', (tester) async {
      await pumpCard(tester, deal(description: 'Wig', iAmBuyer: false), {'identity': null, 'canEdit': true, 'canAnswer': false});
      expect(find.byKey(const ValueKey('item-id-card')), findsNothing);
    });

    testWidgets('at handover the buyer answers Matches, and it is saved', (tester) async {
      final server = await pumpCard(tester, deal(status: AgreementStatus.readyForRelease), recorded(canAnswer: true));
      expect(find.text('Dial *#06# and check the IMEI matches'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('item-id-matches')));
      await settle(tester);
      expect(server.calls.where((c) => c.$1 == 'answerItemIdentity').single.$2, {'agreementId': 'd1', 'matches': true});
      expect(find.text('You said the number matches.'), findsOneWidget);
    });

    testWidgets('“Doesn’t match” is saved and opens the report form with the IMEI/VIN reason', (tester) async {
      final server = await pumpCard(tester, deal(status: AgreementStatus.readyForRelease), recorded(canAnswer: true), routes: [
        GoRoute(path: '/agreements/details/:id/dispute', builder: (_, s) => Scaffold(body: Text('report ${s.pathParameters['id']} ${s.uri.queryParameters['reason']}'))),
      ]);
      await tester.tap(find.byKey(const ValueKey('item-id-mismatch')));
      await settle(tester);
      expect(server.calls.where((c) => c.$1 == 'answerItemIdentity').single.$2, {'agreementId': 'd1', 'matches': false});
      expect(find.text('report d1 identity_mismatch'), findsOneWidget);
    });
  });

  group('the report form', () {
    Future<void> openDispute(WidgetTester tester, {String? reason, Map<String, dynamic>? identity}) {
      final a = deal(status: AgreementStatus.readyForRelease);
      return pumpScreen(tester, DisputeScreen(agreementId: 'd1', initialReason: reason), size: const Size(390, 1400), overrides: [
        ...guestOverrides,
        userProfileProvider.overrideWith(_Profile.new),
        agreementDetailsProvider('d1').overrideWith(() => _Details(a)),
        agreementDisputeCaseProvider('d1').overrideWith(_NoDispute.new),
        itemIdentityProvider('d1').overrideWith((ref) async => identity == null ? ItemIdentityView.none : ItemIdentityView.fromJson(identity)),
      ]);
    }

    bool chosen(WidgetTester tester, String key) =>
        // ignore: deprecated_member_use
        tester.widgetList<RadioListTile<String>>(find.byType(RadioListTile<String>)).any((r) => r.value == key && r.groupValue == key);

    testWidgets('opened from “Doesn’t match”, the IMEI/VIN reason is already chosen', (tester) async {
      await openDispute(tester, reason: identityMismatchReason, identity: recorded(canAnswer: true, buyerCheck: 'MISMATCH'));
      expect(find.text("Not the phone/car the seller listed (IMEI/VIN doesn't match)"), findsOneWidget);
      expect(chosen(tester, identityMismatchReason), isTrue);
    });

    testWidgets('the reason is offered when the seller recorded a number', (tester) async {
      await openDispute(tester, identity: recorded(canAnswer: true));
      expect(find.text("Not the phone/car the seller listed (IMEI/VIN doesn't match)"), findsOneWidget);
      expect(chosen(tester, identityMismatchReason), isFalse);
    });

    testWidgets('no number recorded: the reason is not offered', (tester) async {
      await openDispute(tester);
      expect(find.textContaining('Not the phone/car'), findsNothing);
      expect(find.text('Not as described'), findsOneWidget);
    });

    test('the reason has words, never a code', () {
      expect(disputeReasonLabel(identityMismatchReason), "Not the phone/car the seller listed (IMEI/VIN doesn't match)");
    });
  });
}
