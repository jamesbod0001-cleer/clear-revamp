import 'package:cleer_api/src/services/api/amplify_v5_service_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a pay-code report goes as the signed-in buyer, so the server can count it once per person', () {
    expect(AmplifyV5ServiceClient.signedInLookups, contains('payCodeReport'));
  });

  test('lookups a visitor makes before signing in stay on the public key', () {
    for (final kind in ['payCode', 'sellerProfile', 'storeView', 'guestCodeStart', 'linkOtpStart', 'referrer']) {
      expect(AmplifyV5ServiceClient.signedInLookups, isNot(contains(kind)));
    }
  });
}
