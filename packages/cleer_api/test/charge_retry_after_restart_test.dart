import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/repositories/api/flutterwave/amplify_flutterwave_repository_impl.dart';
import 'package:cleer_api/src/repositories/api/flutterwave/unanswered_charge_store.dart';
import 'package:cleer_api/src/services/api/amplify_flutterwave_proxy_service_client.dart';
import 'package:cleer_api/src/services/api/models/flutterwave/requests/create_charge/create_charge_request.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store implements UnansweredChargeStore {
  final rows = <String, ({String reference, DateTime firstSentAt})>{};
  @override
  Future<({String reference, DateTime firstSentAt})?> read(String k) async => rows[k];
  @override
  Future<void> write(String k, String reference, DateTime firstSentAt) async => rows[k] = (reference: reference, firstSentAt: firstSentAt);
  @override
  Future<void> delete(String k) async => rows.remove(k);
}

/// A provider that never answers: the tap times out or the connection drops.
class _NoAnswer extends AmplifyFlutterwaveProxyServiceClient {
  _NoAnswer() : super(amplifyAPI: APICategory());
  final sent = <String>[];
  @override
  Future<Never> createCharge(CreateChargeRequest body) async {
    sent.add(body.reference);
    throw Exception('connection dropped');
  }
}

/// A charge whose answer never came back must not become two charges, even if the app was closed in between: the
/// next tap sends the same reference, so the server's idempotency key is the same and Flutterwave returns that charge.
void main() {
  const params = CreateChargeParams(agreementId: 'deal-1', amount: 10200, customerId: 'cus_1', paymentMethodId: 'pm_1');

  test('a retry after the app restarts sends the same reference', () async {
    final store = _Store(), provider = _NoAnswer();
    await AmplifyFlutterwaveRepositoryImpl(proxyServiceClient: provider, unansweredStore: store).createCharge(params);
    AmplifyFlutterwaveRepositoryImpl.forgetUnansweredInMemory(); // the app was closed
    await AmplifyFlutterwaveRepositoryImpl(proxyServiceClient: provider, unansweredStore: store).createCharge(params);
    expect(provider.sent, hasLength(2));
    expect(provider.sent[1], provider.sent[0]);
  });

  test('an old unanswered attempt (over 10 minutes) starts a new reference', () async {
    final store = _Store(), provider = _NoAnswer();
    AmplifyFlutterwaveRepositoryImpl.forgetUnansweredInMemory();
    store.rows['deal-1|pm_1'] = (reference: 'old-reference-1', firstSentAt: DateTime.now().subtract(const Duration(minutes: 11)));
    await AmplifyFlutterwaveRepositoryImpl(proxyServiceClient: provider, unansweredStore: store).createCharge(params);
    expect(provider.sent.single, isNot('old-reference-1'));
  });
}
