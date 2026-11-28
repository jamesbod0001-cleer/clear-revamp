import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/ui/auth/login/utils/login_identifier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'international signup and login use the same canonical phone identifier',
    () {
      for (final row in [
        ('US', '4695550123', '+14695550123'),
        ('GB', '07700 900123', '+447700900123'),
        ('IT', '0669812345', '+390669812345'),
      ]) {
        final signup = AbroadSignup(
          countryIso: row.$1,
          phone: row.$2,
          email: 'you@example.com',
        );
        expect(signup.e164, row.$3);
        expect(signup.e164, loginPhoneWithCountry(row.$2, row.$1));
        expect(signup.isValid, isTrue);
      }
      expect(
        const AbroadSignup(
          phone: 'abc123456',
          email: 'you@example.com',
        ).isValid,
        isFalse,
      );
    },
  );
  test(
    'selected country builds the registered phone identifier without typing its code',
    () {
      expect(loginPhoneWithCountry('(469) 555-0123', 'US'), '+14695550123');
      expect(loginPhoneWithCountry('14695550123', 'US'), '+14695550123');
      expect(loginPhoneWithCountry('14165550123', 'CA'), '+14165550123');
      expect(loginPhoneWithCountry('469555012', 'US'), isNull);
      expect(loginPhoneWithCountry('07700 900123', 'GB'), '+447700900123');
      expect(loginPhoneWithCountry('0803 555 1234', 'NG'), '+2348035551234');
      expect(loginPhoneWithCountry('+44 7700 900123', 'US'), '+447700900123');
      expect(loginPhoneWithCountry('', 'US'), isNull);
      expect(loginPhoneWithCountry('you@example.com', 'US'), isNull);
    },
  );
  test('international country codes survive login normalization', () {
    expect(normalizeLoginIdentifier('+1 (469) 555-0123'), '+14695550123');
    expect(normalizeLoginIdentifier('+44 7700 900123'), '+447700900123');
    expect(normalizeLoginIdentifier('0044 7700 900123'), '+447700900123');
    expect(normalizeLoginIdentifier('+234 803 555 1234'), '+2348035551234');
  });
  test(
    'Nigerian local and country-prefixed aliases resolve to the same account',
    () {
      for (final input in ['0803 555 1234', '8035551234', '2348035551234']) {
        expect(normalizeLoginIdentifier(input), '+2348035551234');
      }
      expect(normalizeLoginIdentifier(' you@example.com '), 'you@example.com');
    },
  );
  test('ambiguous foreign numbers and malformed identifiers cannot submit', () {
    for (final input in [
      '',
      '4695550123',
      '+0447700900123',
      '++14695550123',
      '+123',
      '+1234567890123456',
      'abc1234567890',
      'a @example.com',
    ]) {
      expect(normalizeLoginIdentifier(input), isNull, reason: input);
    }
  });
}
