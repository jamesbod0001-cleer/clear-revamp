import 'dart:async';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/steps/success_step.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'screenshots/harness.dart';
final accepted = SampleData.ongoingAgreements.first.copyWith(status: AgreementStatus.awaitingFunding, initiatorRole: InitiatorRole.sender);
class _Accepted extends AcceptAgreementViewModel {
 @override FutureOr<AcceptAgreementState> build(String code) => AcceptAgreementState(
   agreement: accepted, currentStep: AcceptAgreementStep.success,
   agreementPreview: AgreementPreview(shortCode:code, amount:accepted.amount,currency:accepted.currency,disbursementType:accepted.disbursementType,category:accepted.category,description:accepted.description,initiatorRole:accepted.initiatorRole,status:accepted.status));
}
void main(){
 testWidgets('View deal leaves acceptance success and opens the details route', (tester) async {
  await pumpScreen(tester,const Scaffold(body:SuccessStep(shortCode:'TEST-CODE-1234')),
    overrides:[acceptAgreementViewModelProvider('TEST-CODE-1234').overrideWith(_Accepted.new)],
    extraRoutes:[GoRoute(path:AgreementDetailsRoute(id:accepted.id!).location,builder:(_,_)=>const Scaffold(body:Text('Agreement detail destination')))]);
  await tester.pumpAndSettle();
  // A seller who accepted a buyer's offer is told the buyer will pay, and not to send before it's paid.
  expect(find.text('Offer accepted'),findsOneWidget);
  expect(find.textContaining('has been told to pay'),findsOneWidget);
  await tester.tap(find.text('View deal'));
  await tester.pumpAndSettle();
  expect(find.text('Agreement detail destination'),findsOneWidget);
  expect(find.text('Offer accepted'),findsNothing);
 });
}
