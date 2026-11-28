import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';
import 'package:cleer_api/src/mappers/payout_destination_mappers.dart';
import 'package:cleer_api/src/models/ModelProvider.dart' as m;
import 'package:cleer_api/src/repositories/api/payout_destination/amplify_payout_destination_repository_impl.dart';
import 'package:cleer_api/src/services/api/amplify_payout_destination_service_client.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';
m.PayoutDestination bank(String owner) => m.PayoutDestination(accountNumber:'0000000000',bankCode:'TEST',currency:'NGN',bankName:'Test',accountName:'Test Customer',user:m.User(id:owner,identityId:owner,phoneNumber:'+2348000000000',firstName:'Test',lastName:'Customer',flutterwaveCustomerId:'test'));
class Fake extends AmplifyPayoutDestinationServiceClient {
 Fake():super(amplifyAPI:APICategory());
 m.PayoutDestination? saved, racing;
 BackendException? failure;
 int creates=0;
 @override Future<m.PayoutDestination?> queryPayoutDestination(String a,String b) async => saved;
 @override Future<m.PayoutDestination> createPayoutDestination(m.PayoutDestination value) async {
 creates++;
 if(racing!=null){saved=racing;throw BackendException('DynamoDB:ConditionalCheckFailedException');}
 if(failure!=null)throw failure!;
 return saved=value;
 }
}
void main(){
 for(final scenario in ['new','own','other','race-own','race-other','failure']){
 test('bank save: $scenario',()async{
 final fake=Fake();
 if(scenario=='own')fake.saved=bank('owner');
 if(scenario=='other')fake.saved=bank('other');
 if(scenario=='race-own')fake.racing=bank('owner');
 if(scenario=='race-other')fake.racing=bank('other');
 if(scenario=='failure')fake.failure=BackendException('Service unavailable');
 final repo=AmplifyPayoutDestinationRepositoryImpl(amplifyPayoutDestinationServiceClient:fake);
 final result=await repo.createPayoutDestination(bank('owner').toDomain());
 expect(result.isSuccess(),!['other','race-other','failure'].contains(scenario));
 if(scenario=='own'||scenario=='other')expect(fake.creates,0);
 if(scenario.contains('other')){
 expect(fake.saved!.user!.id,'other');
 expect((result.exceptionOrNull() as UnknownDataFailure).code,'BANK_ACCOUNT_ALREADY_LINKED');
 }
 if(scenario=='failure')expect(fake.saved,isNull);
 });
 }
}
