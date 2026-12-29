import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/saved_cards/saved_cards_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/payment_orchestrator/state/payment_orchestrator_state.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/steps/choose_payment_method_step.dart';
import 'package:cleer/ui/profile/saved_cards/saved_cards_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

final _calls = <String>[];

class _Checkout extends PaymentOrchestratorViewModel {
  @override
  Future<PaymentOrchestratorState> build(String agreementId) async =>
      PaymentOrchestratorState(agreement: SampleData.ongoingAgreements.first.copyWith(amount: 10000, currency: 'NGN'));
  @override
  Future<void> payWithSavedCard(SavedCard card) async => _calls.add('saved:${card.id}');
  @override
  Future<void> payWithCard({bool foreignCard = false, bool saveCard = false}) async => _calls.add('new:save=$saveCard');
}

const _card = {'id': 'c1', 'brand': 'MASTERCARD', 'last4': '8381', 'expiryMonth': 9, 'expiryYear': 2032, 'createdAt': null};

/// A stand-in for the server: never calls Flutterwave or AWS.
SavedCardsApi _fakeApi(List<Map<String, dynamic>> cards, {bool usable = true}) => SavedCardsApi((action, input) async {
      _calls.add(action);
      if (action == 'deleteSavedCard') {
        cards.removeWhere((c) => c['id'] == input['cardId']);
        return {'removed': true};
      }
      return {'enabled': true, 'usable': usable, 'maxChargeNaira': 500000, 'cards': cards};
    });

List<dynamic> _checkoutOverrides(SavedCardsApi api) => [
      paymentOrchestratorViewModelProvider('a').overrideWith(_Checkout.new),
      paymentConfigurationProvider.overrideWith((ref) async => {'paymentEnvironment': 'live', 'hostedCardEnabled': true, 'paymentMethods': ['BANK_TRANSFER', 'USSD', 'CARD']}),
      savedCardsApiProvider.overrideWithValue(api),
    ];

void main() {
  setUp(_calls.clear);

  testWidgets('checkout lists saved cards above “Use a new card”, and paying with one uses it', (tester) async {
    await pumpScreen(tester, const Scaffold(body: SingleChildScrollView(child: ChoosePaymentMethodStep(agreementId: 'a'))),
        overrides: [..._checkoutOverrides(_fakeApi([Map.of(_card)]))]);
    expect(find.text('Mastercard •••• 8381'), findsOneWidget);
    expect(find.text('Expires 09/32'), findsOneWidget);
    expect(find.text('Use a new card'), findsOneWidget);
    expect(find.text('Pay with card'), findsNothing);
    final saved = tester.getTopLeft(find.byKey(const ValueKey('saved-card-c1'))).dy;
    final fresh = tester.getTopLeft(find.byKey(const ValueKey('new-card'))).dy;
    expect(saved, lessThan(fresh));
    await tester.tap(find.byKey(const ValueKey('saved-card-c1')));
    await tester.pump();
    expect(_calls, contains('saved:c1'));
  });

  testWidgets('“Save this card for next time” is off by default and goes with a new card when ticked', (tester) async {
    await pumpScreen(tester, const Scaffold(body: SingleChildScrollView(child: ChoosePaymentMethodStep(agreementId: 'a'))),
        overrides: [..._checkoutOverrides(_fakeApi([]))]);
    expect(find.text('Pay with card'), findsOneWidget);
    final box = find.byKey(const ValueKey('save-card-checkbox'));
    expect(tester.widget<CheckboxListTile>(box).value, isFalse);
    await tester.tap(find.byKey(const ValueKey('new-card')));
    await tester.pump();
    expect(_calls.last, 'new:save=false');
    await tester.tap(box);
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(box).value, isTrue);
    await tester.tap(find.byKey(const ValueKey('new-card')));
    await tester.pump();
    expect(_calls.last, 'new:save=true');
  });

  testWidgets('under a security hold no saved card is offered and the buyer is told why', (tester) async {
    await pumpScreen(tester, const Scaffold(body: SingleChildScrollView(child: ChoosePaymentMethodStep(agreementId: 'a'))),
        overrides: [..._checkoutOverrides(_fakeApi([Map.of(_card)], usable: false))]);
    expect(find.text('Mastercard •••• 8381'), findsNothing);
    expect(find.text('Pay with card'), findsOneWidget);
    expect(find.byKey(const ValueKey('saved-card-note')), findsOneWidget);
  });

  testWidgets('the Saved cards screen lists cards and deletes one after a confirm', (tester) async {
    final cards = [Map<String, dynamic>.of(_card)];
    await pumpScreen(tester, const SavedCardsScreen(), overrides: [savedCardsApiProvider.overrideWithValue(_fakeApi(cards))]);
    expect(find.text('Mastercard •••• 8381'), findsOneWidget);
    await tester.tap(find.byKey(const Key('remove-card-c1')));
    await tester.pumpAndSettle();
    expect(find.text('Remove this card?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-remove-card')));
    await tester.pumpAndSettle();
    expect(_calls, contains('deleteSavedCard'));
    expect(cards, isEmpty);
    expect(find.byKey(const Key('saved-cards-none')), findsOneWidget);
    expect(find.text('Card removed'), findsOneWidget);
  });
}
