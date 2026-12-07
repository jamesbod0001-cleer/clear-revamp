import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a refusal that arrives whole as CODE|sentence shows only the sentence', () {
    const join = DataFailure.unknown(code: 'BackendException', message: 'CANNOT_JOIN_OWN_AGREEMENT|You created this agreement.');
    expect(failureText(join), 'You created this agreement.');
    expect(userErrorText(Exception('x'), message: 'WRONG_CODE|That code is wrong or has expired. Send a new one.'), 'That code is wrong or has expired. Send a new one.');
  });

  test('a refusal with no sentence never shows its code', () {
    final text = failureText(const DataFailure.unknown(code: 'BackendException', message: 'CREATE_FAILED|CREATE_FAILED'));
    expect(text, isNot(contains('CREATE_FAILED')));
    expect(text, isNot(contains('|')));
    expect(failureText(const DataFailure.unknown(code: 'BackendException', message: 'CHANGED|CHANGED')), contains('Refresh'));
  });

  test('the gateway splits the code from the sentence', () {
    final refusal = BackendException.fromServer('PAYMENT_NOT_CONFIRMED|We haven’t received confirmation of this payment yet.');
    expect(refusal.code, 'PAYMENT_NOT_CONFIRMED');
    expect(refusal.message, 'We haven’t received confirmation of this payment yet.');
    expect(failureText(refusal), refusal.message);
    final plain = BackendException.fromServer('Write failed');
    expect(plain.code, isNull);
    expect(plain.message, 'Write failed');
  });

  test('a declined payment says why in a plain sentence', () {
    for (final failure in const [
      DataFailure.insufficientFunds(),
      DataFailure.transactionLimitExceeded(),
      DataFailure.paymentDeclined(),
      DataFailure.verificationFailed(),
      DataFailure.invalidCard(),
    ]) {
      final text = userErrorText(failure);
      expect(text, isNot(contains('CLR-')), reason: '$failure');
      expect(text, isNot(contains('Something went wrong')), reason: '$failure');
    }
    expect(userErrorText(const DataFailure.paymentDeclined()), contains('declined'));
  });

  test('a lock number is read in the forms Nigerians type, and refused when it cannot be one', () {
    for (final typed in ['08031234567', '2348031234567', '0803-123-4567', '+234 0803 123 4567', '+2348031234567', '803 123 4567']) {
      expect(lockPhoneE164(typed), '+2348031234567', reason: typed);
    }
    expect(lockPhoneE164('+1 (202) 555-0199'), '+12025550199');
    for (final typed in ['', '0803', '080312345678', '01031234567', '+2342348031234567', 'abc']) {
      expect(lockPhoneE164(typed), isNull, reason: typed);
    }
  });
}
