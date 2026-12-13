import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/payment_orchestrator/state/payment_orchestrator_state.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/payment_orchestrator_view.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

// A ₦2,500 wig with a ₦2,000 courier; the buyer pays the payment fee on top.
final _deal = SampleData.ongoingAgreements.first.copyWith(
  status: AgreementStatus.awaitingFunding,
  amount: 4500, deliveryFee: 2000, description: 'Human hair wig, 18 inch', feeBearer: 'SENDER',
  sender: SampleData.guestUser.copyWith(email: 'buyer.own@example.com'),
);

class _Checkout extends PaymentOrchestratorViewModel {
  _Checkout(this.agreement);
  final Agreement agreement;
  @override
  Future<PaymentOrchestratorState> build(String agreementId) async =>
      PaymentOrchestratorState(agreement: agreement, currentStep: PaymentOrchestratorStep.choosePaymentMethod);
}

Future<void> _open(WidgetTester tester, Agreement a) => pumpScreen(tester, PaymentOrchestratorView(agreement: a),
    size: const Size(390, 1400),
    overrides: [
      paymentOrchestratorViewModelProvider(a.id!).overrideWith(() => _Checkout(a)),
      paymentConfigurationProvider.overrideWith((ref) async => {'paymentEnvironment': 'sandbox', 'paymentMethods': ['BANK_TRANSFER', 'USSD']}),
    ]);

void main() {
  // A phone with nothing switched on: "Ask again before money moves" is read from the phone's own storage.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('the payment page says what the money is for, never the payer’s own email', (tester) async {
    await _open(tester, _deal);
    final header = find.byKey(const ValueKey('pay-header'));
    expect(find.descendant(of: header, matching: find.text('Amount to pay')), findsOneWidget);
    expect(find.descendant(of: header, matching: find.text(naira(_deal.breakdown.buyerTotal))), findsOneWidget);
    expect(find.descendant(of: header, matching: find.text('Paying for')), findsOneWidget);
    expect(find.descendant(of: header, matching: find.text('Human hair wig')), findsOneWidget);
    expect(find.textContaining('example.com'), findsNothing);
    expect(find.textContaining('b***'), findsNothing);
    expect(find.text('Test payments · No real money is moved.'), findsOneWidget);
    await snap(tester, 'payment-header');
  });

  testWidgets('Payment confirmed shows what the buyer was charged, with the split', (tester) async {
    final paid = _deal.copyWith(status: AgreementStatus.funded);
    await _open(tester, paid);
    expect(find.text('Payment confirmed'), findsWidgets);
    expect(find.text('You paid'), findsOneWidget);
    final total = paid.breakdown.buyerTotal;
    expect(total, greaterThan(paid.amount), reason: 'the buyer fee is on top of item and delivery');
    expect(tester.widget<Text>(find.byKey(const ValueKey('paid-total'))).data, naira(total));
    expect(find.text('Agreement amount'), findsNothing, reason: 'the item price alone is not what was paid');
    await snap(tester, 'payment-confirmed');
  });
}
