import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_api/cleer_api.dart' show kycRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Profile → Security settings the server keeps beside the sign-in service (amplify/functions/shared/account-preferences.ts):
/// "Codes when abroad" and when the password was last changed.
class SecuritySettings {
  const SecuritySettings({this.abroadCodes = false, this.email, this.emailVerified = false, this.passwordChangedAt});
  factory SecuritySettings.fromJson(Map<String, dynamic> j) => SecuritySettings(
        abroadCodes: j['abroadCodes'] == true,
        email: j['email'] as String?,
        emailVerified: j['emailVerified'] == true,
        passwordChangedAt: DateTime.tryParse('${j['passwordChangedAt'] ?? ''}')?.toLocal(),
      );
  static const none = SecuritySettings();

  /// Codes Cleer texts also go to [email].
  final bool abroadCodes;
  final String? email;
  final bool emailVerified;
  final DateTime? passwordChangedAt;
}

final securitySettingsProvider = FutureProvider.autoDispose<SecuritySettings>((ref) async {
  if (ref.watch(guestModeProvider)) return SecuritySettings.none;
  return SecuritySettings.fromJson((await ref.read(kycRepositoryProvider).accountAction('securitySettings', const {})).getOrThrow());
});

/// What Profile and Change password ask of the server. Each throws with the server's sentence when it refuses.
class SecuritySettingsActions {
  SecuritySettingsActions(this._ref);
  final Ref _ref;

  Future<Map<String, dynamic>> _act(String action, [Map<String, dynamic> payload = const {}]) async =>
      (await _ref.read(kycRepositoryProvider).accountAction(action, payload)).getOrThrow();

  /// "Codes when abroad" on or off. On needs a verified email (the server says VERIFY_EMAIL otherwise).
  Future<void> setAbroadCodes(bool enabled) async {
    await _act('abroadCodesSet', {'enabled': enabled});
    _ref.invalidate(securitySettingsProvider);
  }

  /// Notes the time of a password change made in the app, for "Last changed …". Never in the way if it fails.
  Future<void> passwordChanged() async {
    try {
      await _act('passwordChanged');
    } catch (_) {}
    _ref.invalidate(securitySettingsProvider);
  }

  /// Change phone number, step one: the current password lets Cleer text a code to [phone] for 15 minutes
  /// (amplify/functions/shared/contact-change.ts). The current number and email are told.
  Future<void> approvePhoneChange({required String password, required String phone}) async {
    await _act('approvePhoneChange', {'password': password, 'phone': phone});
  }

  /// "I've updated my NIN · refresh my name": a request staff check against NIMC or NIBSS. True when one was already open.
  Future<bool> requestNameRefresh() async => (await _act('nameRefresh'))['alreadyRequested'] == true;
}

final securitySettingsActionsProvider = Provider<SecuritySettingsActions>(SecuritySettingsActions.new);

/// The code step of Change password: a code texted to the number the account already holds, confirmed by the sign-in
/// service. With "Codes when abroad" on it also goes to the verified email.
abstract class PasswordCodeService {
  Future<void> send();
  Future<void> confirm(String code);
}

class CognitoPasswordCodeService implements PasswordCodeService {
  const CognitoPasswordCodeService();
  static const _meta = {'purpose': 'PASSWORD_CHANGE'};

  @override
  Future<void> send() => Amplify.Auth.sendUserAttributeVerificationCode(
        userAttributeKey: AuthUserAttributeKey.phoneNumber,
        options: const SendUserAttributeVerificationCodeOptions(
          pluginOptions: CognitoSendUserAttributeVerificationCodePluginOptions(clientMetadata: _meta),
        ),
      );

  @override
  Future<void> confirm(String code) => Amplify.Auth.confirmUserAttribute(userAttributeKey: AuthUserAttributeKey.phoneNumber, confirmationCode: code);
}

final passwordCodeServiceProvider = Provider<PasswordCodeService>((ref) => const CognitoPasswordCodeService());

/// Change phone number, after the server's approval: the sign-in service texts a code to the new number and keeps the
/// old one on the account until that code is confirmed.
abstract class PhoneChangeService {
  Future<void> request(String phone);
  Future<void> resend();
  Future<void> confirm(String code);
}

class CognitoPhoneChangeService implements PhoneChangeService {
  CognitoPhoneChangeService(this._ref);
  final Ref _ref;

  @override
  Future<void> request(String phone) async {
    await Amplify.Auth.updateUserAttribute(userAttributeKey: AuthUserAttributeKey.phoneNumber, value: phone);
  }

  @override
  Future<void> resend() => Amplify.Auth.sendUserAttributeVerificationCode(userAttributeKey: AuthUserAttributeKey.phoneNumber);

  /// Confirms the code, then the profile is read again from the sign-in service so it shows the new number.
  @override
  Future<void> confirm(String code) async {
    await Amplify.Auth.confirmUserAttribute(userAttributeKey: AuthUserAttributeKey.phoneNumber, confirmationCode: code);
    await _ref.read(authUseCaseProvider.notifier).refreshProfile();
  }
}

final phoneChangeServiceProvider = Provider<PhoneChangeService>(CognitoPhoneChangeService.new);
