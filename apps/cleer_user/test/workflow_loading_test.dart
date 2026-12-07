import 'dart:async';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/api/api_subscription_status_provider.dart';
import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/milestone/milestone_provider.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/use_cases/agreement/agreement_use_case.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/payment_method/payment_method.dart';
import 'package:cleer_core/models/milestone/milestone.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';
final user=SampleData.guestUser;
final deal=SampleData.ongoingAgreements.first;
class Profile extends UserProfile {
 @override FutureOr<User?> build()=>user;
 void change(User? value)=>state=AsyncData(value);
}
class Repo implements AgreementRepository {
 int reads=0;
 @override Future<ResultDart<List<Agreement>,DataFailure>> getUserOngoingAgreements()async{reads++;return const Success([]);}
 @override Stream<Agreement> observeUserAgreementsUpdates()=>const Stream.empty();
 @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
class Deals extends UserOngoingAgreements {
 Deals(this.items);final List<Agreement> items;
 @override FutureOr<List<Agreement>> build()=>items;
}
class Stages extends AgreementMilestones {
 Stages(this.load);final Future<List<Milestone>> Function(String) load;
 @override Future<List<Milestone>> build(String id)=>load(id);
}
class AgreementRead extends AgreementUseCase {
 @override void build(){}
 @override Future<ResultDart<Agreement,DataFailure>> getAgreement(String id)async=>Success(deal);
}
class Detail extends AgreementDetails {
 @override FutureOr<Agreement> build(String id)=>deal;
}
class Methods implements FlutterwaveRepository {
 final reads=<String>[];
 @override Future<ResultDart<PaymentMethod,DataFailure>> getPaymentMethod(String id)async {
  reads.add(id); return Success(PaymentMethod(id:id,type:PaymentMethodType.opay));
 }
 @override dynamic noSuchMethod(Invocation i)=>super.noSuchMethod(i);
}
void main(){
 testWidgets('profile edits do not restart agreement reads; account switches do', (tester)async{
  final repo=Repo();final c=ProviderContainer(overrides:[
   userProfileProvider.overrideWith(Profile.new),agreementRepositoryProvider.overrideWithValue(repo),
   apiSubscriptionStatusProvider.overrideWith((ref)=>const Stream.empty()),
   connectionStatusProvider.overrideWith((ref)=>const Stream.empty()),
   liveChangesProvider.overrideWith((ref)=>const Stream.empty()),
  ]);
  c.listen(userOngoingAgreementsProvider,(_,__){});
  await tester.pump();await c.read(userOngoingAgreementsProvider.future);expect(repo.reads,1);
  (c.read(userProfileProvider.notifier) as Profile).change(user.copyWith(firstName:'Changed'));
  await tester.pump();expect(repo.reads,1);
  (c.read(userProfileProvider.notifier) as Profile).change(user.copyWith(id:'different-account'));
  await tester.pump();await c.read(userOngoingAgreementsProvider.future);expect(repo.reads,2);
  (c.read(userProfileProvider.notifier) as Profile).change(null);await tester.pump();
  expect(await c.read(userOngoingAgreementsProvider.future),isEmpty);expect(repo.reads,2);
  c.dispose();await tester.pump();
 });
 testWidgets('unpaid agreements never count as protected funds', (tester)async{
  final c=ProviderContainer(overrides:[userProfileProvider.overrideWith(Profile.new),userOngoingAgreementsProvider.overrideWith(()=>Deals([
   deal.copyWith(status:AgreementStatus.awaitingRecipient,senderId:user.id,amount:2000),
   deal.copyWith(status:AgreementStatus.awaitingFunding,senderId:user.id,amount:3000),
   deal.copyWith(status:AgreementStatus.funded,disbursementType:DisbursementType.oneTime,amount:4000),
  ]))]);
  expect(await c.read(currentlyProtectedAmountProvider.future),4000);
  c.dispose();await tester.pump();
 });
 testWidgets('independent milestone reads start together', (tester)async{
  final pending=<String,Completer<List<Milestone>>>{};
  final c=ProviderContainer(overrides:[
   userOngoingAgreementsProvider.overrideWith(()=>Deals([for(final id in ['a','b'])deal.copyWith(id:id,status:AgreementStatus.inProgress,disbursementType:DisbursementType.milestones)])),
   agreementMilestonesProvider.overrideWith(()=>Stages((id)=>(pending[id]=Completer<List<Milestone>>()).future)),
  ]);
  final result=c.read(currentlyProtectedAmountProvider.future);await tester.pump();
  expect(pending.keys,containsAll(['a','b']));
  for(final p in pending.values)p.complete([]);
  expect(await result,0);
  c.dispose();await tester.pump();
 });
 testWidgets('saved methods reload only when their IDs or account change', (tester)async{
  final methods=Methods();final c=ProviderContainer(overrides:[
   userProfileProvider.overrideWith(Profile.new),flutterwaveRepositoryProvider.overrideWithValue(methods),
  ]);
  await c.read(userProfileProvider.future);
  final profile=c.read(userProfileProvider.notifier) as Profile;
  final withMethod=user.copyWith(flutterwavePaymentMethodIds:['a']);profile.change(withMethod);
  c.listen(flutterwaveSavedPaymentMethodsProvider,(_,__){});
  await c.read(flutterwaveSavedPaymentMethodsProvider.future);expect(methods.reads,['a']);
  profile.change(withMethod.copyWith(firstName:'Changed'));await tester.pump();expect(methods.reads,['a']);
  profile.change(withMethod.copyWith(flutterwavePaymentMethodIds:['b']));await tester.pump();
  await c.read(flutterwaveSavedPaymentMethodsProvider.future);expect(methods.reads,['a','b']);
  profile.change(withMethod.copyWith(id:'other',flutterwavePaymentMethodIds:['b']));await tester.pump();
  await c.read(flutterwaveSavedPaymentMethodsProvider.future);expect(methods.reads,['a','b','b']);
  c.dispose();await tester.pump();
 });
 testWidgets('checkout opens even while saved payment methods are unavailable', (tester)async{
  final methods=Completer<List<PaymentMethod>>();
  final c=ProviderContainer(overrides:[
   agreementUseCaseProvider.overrideWith(AgreementRead.new),agreementDetailsProvider(deal.id!).overrideWith(Detail.new),
   flutterwaveSavedPaymentMethodsProvider.overrideWith((ref)=>methods.future),
  ]);
  final p=paymentOrchestratorViewModelProvider(deal.id!);c.listen(p,(_,__){});
  await tester.pump();expect(c.read(p).hasValue,isTrue);
  methods.completeError(const DataFailure.unknown(message:'Saved methods unavailable'));await tester.pump();
  expect(c.read(p).hasValue,isTrue);expect(c.read(p).hasError,isFalse);
  c.dispose();await tester.pump();
 });
}
