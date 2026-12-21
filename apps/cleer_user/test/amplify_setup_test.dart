import 'package:cleer/config/amplify_setup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the push plugin is only for a backend that has push set up', () {
    expect(backendHasPush('{"auth":{},"data":{},"storage":{}}'), isFalse, reason: 'testing: no notifications part');
    expect(backendHasPush('{"auth":{},"notifications":{"amazon_pinpoint_app_id":"x","channels":["APNS"]}}'), isTrue);
    // A model field that merely contains the word is not push being set up.
    expect(backendHasPush('{"data":{"model_introspection":{"models":{"User":{"fields":{"notificationPreferences":{}}}}}}}'), isFalse);
    expect(backendHasPush('not json'), isFalse);
  });
}
