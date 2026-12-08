// Batch 1 of the prototype alignment: buying at home from abroad folds into the normal Send funds flow.
// The details step asks where goods go (or where work happens), who in Nigeria receives and checks it,
// and explains how the money moves for that choice. The review names that person.
import 'dart:async';

import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/additional_details_step.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/agreement_review_step.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/widgets/custom_text_form_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

const _send = AgreementType.send;

class _Goods extends CreateAgreementViewModel {
  @override
  FutureOr<CreateAgreementState> build(AgreementType type) {
    final base = super.build(type) as CreateAgreementState;
    return base.copyWith(
      currentStep: CreateAgreementStep.additionalDetails,
      formData: base.formData.copyWith(
        amount: '685000',
        invitedPhone: '+2348031234567',
        category: AgreementCategory.physicalGoods,
        disbursementType: DisbursementType.oneTime,
      ),
    );
  }
}

class _Services extends _Goods {
  @override
  FutureOr<CreateAgreementState> build(AgreementType type) {
    final base = super.build(type) as CreateAgreementState;
    return base.copyWith(formData: base.formData.copyWith(category: AgreementCategory.servicesWork));
  }
}

class _ReviewWithChecker extends _Goods {
  @override
  FutureOr<CreateAgreementState> build(AgreementType type) {
    final base = super.build(type) as CreateAgreementState;
    return base.copyWith(
      currentStep: CreateAgreementStep.review,
      formData: base.formData.copyWith(
        releaseDate: DateTime(2026, 11, 2),
        description: 'Hisense 270L fridge',
        goodsDestination: GoodsDestination.familyOrFriendInNigeria,
        trustedPerson: const TrustedPersonDraft(name: 'Folasade Bakare', phone: '8023456789', relationship: 'PARENT'),
      ),
    );
  }
}

ProviderContainer _container(WidgetTester tester, Type screen) => ProviderScope.containerOf(tester.element(find.byType(screen)));

CreateAgreementFormData _form(WidgetTester tester) =>
    _container(tester, AdditionalDetailsStep).read(createAgreementViewModelProvider(_send)).value!.formData;

/// The text field under a labelled CustomTextFormField.
Finder _field(String label) =>
    find.descendant(of: find.ancestor(of: find.text(label), matching: find.byType(CustomTextFormField)), matching: find.byType(TextField));

Future<void> _pumpDetails(WidgetTester tester, CreateAgreementViewModel Function() vm) => pumpScreen(
      tester,
      const Scaffold(body: SafeArea(child: AdditionalDetailsStep(type: _send))),
      size: const Size(390, 2400),
      overrides: [...guestOverrides, createAgreementViewModelProvider(_send).overrideWith(vm)],
    );

void main() {
  testWidgets('goods: the buyer says where it goes and who checks it; the explainer follows the choice', (tester) async {
    await _pumpDetails(tester, _Goods.new);

    expect(find.text('Where is it being delivered?'), findsOneWidget);
    expect(find.text('Delivered in Nigeria'), findsOneWidget);
    expect(find.text('To family or a friend in Nigeria'), findsOneWidget);
    expect(find.text('Shipped abroad'), findsOneWidget);
    expect(find.text('Not open yet'), findsNothing);
    expect(find.byKey(const ValueKey('moneyMoves')), findsNothing, reason: 'nothing chosen yet');
    expect(find.text('Where should it be delivered?'), findsNothing, reason: 'the address comes with the choice');

    // Shipping abroad is open for a one-off sale: the buyer gives the address abroad, and duty is the receiver's.
    await tester.tap(find.text('Shipped abroad'));
    await settle(tester);
    expect(_form(tester).goodsDestination, GoodsDestination.shippedAbroad);
    expect(find.text('Where abroad is it going?'), findsOneWidget);
    expect(find.text('Postcode'), findsNothing, reason: 'asked once the country is known to use one');
    // How the money moves is three short lines, the same for every choice.
    expect(find.text('You pay. It is held safely.'), findsOneWidget);
    expect(find.text('Import duty is paid by the receiver on arrival.'), findsOneWidget, reason: 'said once');
    expect(_form(tester).dropoff, isNull, reason: 'no address yet');

    await tester.tap(find.text('To family or a friend in Nigeria'));
    await settle(tester);
    expect(_form(tester).goodsDestination, GoodsDestination.familyOrFriendInNigeria);
    expect(find.text('The seller delivers.'), findsOneWidget);
    expect(find.text('Their full name'), findsOneWidget);

    await tester.enterText(_field('Their full name'), 'Folasade Bakare');
    // Typed the way people write it: with the leading 0.
    await tester.enterText(_field('Their Nigerian number'), '08023456789');
    await settle(tester);
    expect(_form(tester).trustedPerson?.phone, '8023456789');

    await tester.tap(find.text('Parent'));
    await settle(tester);
    expect(_form(tester).trustedPerson?.relationship, 'PARENT');

    // Complete details fold into a summary card; Change opens them again.
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.text('Folasade Bakare · Parent'), findsOneWidget);
    expect(find.text('0802 345 6789 · Receives it and checks it for you'), findsOneWidget);
    expect(find.text('Their full name'), findsNothing);
    await tester.tap(find.text('Change'));
    await settle(tester);
    expect(find.text('Their full name'), findsOneWidget);

    // Delivered to the buyer in person needs nobody else, only where it goes (kept from the seller).
    await tester.tap(find.text('Delivered in Nigeria'));
    await settle(tester);
    expect(find.text('Their full name'), findsNothing);
    expect(find.text('You confirm. The seller is paid.'), findsOneWidget);
    expect(find.text('Where should it be delivered?'), findsOneWidget);
    expect(find.text('Only used to price delivery. The seller sees the area, never the street or phone.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Street and area'), '5 Bode Thomas Street, Surulere');
    await tester.enterText(find.widgetWithText(TextField, 'Phone the courier can call'), '08098765432');
    await settle(tester);
    expect(_form(tester).dropoff, isNull, reason: 'no state yet');
  });

  testWidgets('services: on site switches release to milestones and names the checker', (tester) async {
    await _pumpDetails(tester, _Services.new);

    expect(find.text('Where is the work done?'), findsOneWidget);
    await tester.tap(find.text('On site in Nigeria'));
    await settle(tester);
    expect(_form(tester).serviceLocation, ServiceLocation.onSiteInNigeria);
    expect(_form(tester).disbursementType, DisbursementType.milestones);
    expect(find.byKey(const ValueKey('moneyMoves')), findsOneWidget);
    expect(find.text('Their full name'), findsOneWidget);

    await tester.tap(find.text('Done remotely'));
    await settle(tester);
    expect(find.text('Their full name'), findsNothing);
    expect(find.text('The seller delivers.'), findsOneWidget);
  });

  testWidgets('the review names who receives and checks it', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: SafeArea(child: AgreementReviewStep(type: _send))),
      size: const Size(390, 1600),
      overrides: [...guestOverrides, createAgreementViewModelProvider(_send).overrideWith(_ReviewWithChecker.new)],
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Delivered'), findsOneWidget);
    expect(find.text('To Folasade Bakare (Parent) · 0802 345 6789'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
