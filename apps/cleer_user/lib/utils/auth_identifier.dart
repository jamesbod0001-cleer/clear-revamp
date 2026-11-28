import 'package:cleer_core/data/countries.dart';

/// Explicit international prefixes take priority. Bare local numbers are Nigerian.
/// Never guess a foreign country from a number without its country code.
String? normalizeLoginIdentifier(String value) {
  final input = value.trim();
  if (input.contains('@')) {
    return RegExp(r'^\S+@\S+\.\S+$').hasMatch(input) ? input : null;
  }
  if (!RegExp(r'^[+\d\s().-]+$').hasMatch(input)) return null;
  var phone = input.replaceAll(RegExp(r'[\s().-]'), '');
  if (phone.startsWith('00')) phone = '+${phone.substring(2)}';
  if (phone.startsWith('+')) {
    return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(phone) ? phone : null;
  }
  if (RegExp(r'^0[789]\d{9}$').hasMatch(phone)) {
    return '+234${phone.substring(1)}';
  }
  if (RegExp(r'^[789]\d{9}$').hasMatch(phone)) return '+234$phone';
  if (RegExp(r'^234[789]\d{9}$').hasMatch(phone)) return '+$phone';
  return null;
}

/// Build the same country-prefixed identifier used at signup. An explicitly
/// pasted international number wins over the selected country.
String? loginPhoneWithCountry(String value, String countryIso) {
  final input = value.trim();
  if (input.startsWith('+') || input.startsWith('00')) {
    return normalizeLoginIdentifier(input);
  }
  if (!RegExp(r'^[\d\s().-]+$').hasMatch(input)) return null;
  var national = input.replaceAll(RegExp(r'[\s().-]'), '');
  if (national.isEmpty) return null;
  if (countryIso == 'NG') return normalizeLoginIdentifier(national);
  if (countryIso == 'US' || countryIso == 'CA') {
    if (national.length == 11 && national.startsWith('1'))
      national = national.substring(1);
    if (national.length != 10) return null;
  }
  // Italy retains a significant leading zero; common national trunk zeros in
  // other signup countries are omitted from the international identifier.
  if (countryIso != 'IT') national = national.replaceFirst(RegExp(r'^0+'), '');
  return normalizeLoginIdentifier('${countryByIso(countryIso).dial}$national');
}
