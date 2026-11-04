import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/payment_orchestrator/state/payment_orchestrator_state.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/steps/choose_payment_method_step.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';
class _Checkout extends PaymentOrchestratorViewModel {
  @override
  Future<PaymentOrchestratorState> build(String agreementId) async => PaymentOrchestratorState(agreement: SampleData.ongoingAgreements.first.copyWith(amount: 1000));
}
void main() {
  testWidgets('v4-only checkout offers bank and USSD without a broken card button', (tester) async {
    await pumpScreen(tester, const Scaffold(body: ChoosePaymentMethodStep(agreementId: 'a')), overrides: [
      paymentOrchestratorViewModelProvider('a').overrideWith(_Checkout.new),
      paymentConfigurationProvider.overrideWith((ref) async => {'paymentEnvironment': 'live', 'hostedCardEnabled': false, 'paymentMethods': ['BANK_TRANSFER', 'USSD']}),
    ]);
    expect(find.textContaining('USSD'), findsOneWidget);
    expect(find.text('Pay with Bank Transfer'), findsOneWidget);
    expect(find.text('Pay with Card'), findsNothing);
  });
}
