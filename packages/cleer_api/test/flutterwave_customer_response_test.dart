import 'dart:convert';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:async/async.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';
import 'package:cleer_api/src/services/api/amplify_flutterwave_proxy_service_client.dart';
import 'package:cleer_api/src/services/api/models/flutterwave/models/name/name_object.dart';
import 'package:cleer_api/src/services/api/models/flutterwave/models/phone/phone_object.dart';
import 'package:cleer_api/src/services/api/models/flutterwave/requests/create_customer/create_customer_request.dart';
import 'package:flutter_test/flutter_test.dart';

class _PaymentApi extends APICategory {
  _PaymentApi(this.customer);

  final Map<String, dynamic> customer;

  @override
  GraphQLOperation<T> mutate<T>({required GraphQLRequest<T> request}) {
    expect(request.variables['endpoint'], '/customers');
    final result = jsonEncode({
      'flutterwaveProxy': jsonEncode({
        'status': 'success',
        'message': 'Created',
        'data': customer,
      }),
    });
    return GraphQLOperation(
      CancelableOperation.fromValue(GraphQLResponse<T>(data: result as T, errors: const [])),
    );
  }
}

void main() {
  final request = CreateCustomerRequest(
    email: 'buyer@example.test',
    name: NameObject(first: 'Test', last: 'Buyer'),
    phone: PhoneObject(countryCode: '234', number: '8012345678'),
  );

  test('customer creation accepts a response with just the provider ID', () async {
    final service = AmplifyFlutterwaveProxyServiceClient(
      amplifyAPI: _PaymentApi({'id': 'cus_sandbox'}),
    );

    final result = await service.createCustomer(request, 'test-attempt');
    expect(result.data, 'cus_sandbox');
  });

  test('customer creation rejects a response without an ID', () async {
    final service = AmplifyFlutterwaveProxyServiceClient(amplifyAPI: _PaymentApi({}));

    await expectLater(service.createCustomer(request, 'test-attempt'),
      throwsA(isA<BackendException>()));
  });
}
