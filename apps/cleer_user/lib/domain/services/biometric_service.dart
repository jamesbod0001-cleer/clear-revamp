import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'biometric_service.g.dart';

/// Gap 16 — biometric quick unlock.
/// pubspec: local_auth: ^2.3.0, flutter_secure_storage: ^9.2.2
/// iOS Info.plist: NSFaceIDUsageDescription. Android: USE_BIOMETRIC permission + FlutterFragmentActivity.
class BiometricService {
  BiometricService(this._auth, this._storage);
  final LocalAuthentication _auth;
  final FlutterSecureStorage _storage;
  static const _enabledKey = 'cleer.biometric.enabled';

  Future<bool> isAvailable() async =>
      await _auth.canCheckBiometrics && (await _auth.getAvailableBiometrics()).isNotEmpty;

  Future<bool> isEnabled() async => (await _storage.read(key: _enabledKey)) == 'true';

  Future<void> setEnabled(bool v) => _storage.write(key: _enabledKey, value: '$v');

  /// Returns true when the user passes the biometric prompt.
  /// The Cognito session itself stays in Amplify's secure store — this only gates access to it.
  Future<bool> unlock({String reason = 'Unlock Cleer'}) => _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true),
      );
}

@Riverpod(keepAlive: true)
BiometricService biometricService(Ref ref) =>
    BiometricService(LocalAuthentication(), const FlutterSecureStorage());

@riverpod
Future<bool> biometricEnabled(Ref ref) => ref.watch(biometricServiceProvider).isEnabled();
