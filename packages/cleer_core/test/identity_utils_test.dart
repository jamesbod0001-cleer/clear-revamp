import 'package:cleer_core/utils/identity_utils.dart';
import 'package:test/test.dart';

// The same cases as amplify/functions/shared/name-match.test.ts: the app and the payout check must agree.
void main() {
  bool match(String account, String first, String last) =>
      IdentityUtils.identityNamesMatch(account: account, first: first, last: last);

  test('a bank’s spelling of the same name passes: hyphen, joined words, one initial', () {
    for (final bank in [
      'Omotoke Nun-Dada',
      'omotoke nundada',
      'omotoke N dada',
      'DADA OMOTOKE NUN',
      'Dada, Omotoke N.',
      'Omotoke Grace Nun Dada',
    ]) {
      expect(match(bank, 'omotoke', 'nun dada'), isTrue, reason: bank);
    }
    expect(match('Omotoke Nun Dada', 'Omotoke', 'Nundada'), isTrue);
    expect(match('Chukwu Emeka Obi', 'Chukwuemeka', 'Obi'), isTrue);
  });

  test('names the old app rule refused are accepted, as the payout check accepts them', () {
    expect(match('NUNDADA OKORO', 'Nun-Dada', 'Okoro'), isTrue);
    expect(match('ABDULRAHMAN BELLO', 'Abdul Rahman', 'Bello'), isTrue);
    expect(match('JOSE BELLO', 'José', 'Bello'), isTrue);
    expect(match('BO LI', 'Bo', 'Li'), isTrue);
    expect(match('ADEBAYO SOLA', 'Adébáyọ̀', 'Ṣọlá'), isTrue);
  });

  test('a different person still fails', () {
    for (final bank in [
      'Omotoke Dada',
      'Omotoke Nun',
      'Nundada',
      'O N Dada',
      'O Nundada',
      'Omotola Nun Dada',
      'Omotoke Nun Dare',
      'Tunde Nun Dada',
      'N Dada',
      'Omotoke N D',
      '',
    ]) {
      expect(match(bank, 'omotoke', 'nun dada'), isFalse, reason: bank);
    }
    expect(match('J Smith', 'John', 'Smith'), isFalse);
    expect(match('John Smith', 'John', ''), isFalse);
  });

  test('plain matches behave as before', () {
    expect(match('ADA NGOZI OBI', 'Ada', 'Obi'), isTrue);
    expect(match('OBI ADA', 'Ada', 'Obi'), isTrue);
  });

  test('a business account is the registered name, with LTD and LIMITED the same', () {
    expect(IdentityUtils.businessNamesMatch('Adaeze Styles Ltd', 'ADAEZE STYLES LIMITED'), isTrue);
    expect(IdentityUtils.businessNamesMatch('Adaeze Styles', 'ADAEZE STYLES LIMITED'), isFalse);
    expect(IdentityUtils.businessNamesMatch('', ''), isFalse);
  });
}
