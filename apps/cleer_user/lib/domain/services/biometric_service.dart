import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'biometric_service.g.dart';

/// Gap 16 — biometric quick unlock.
/// pubspec: local_auth: ^2.3.0, flutter_secure_storage: ^9.2.2
/// iOS Info.plist: NSFaceIDUsageDescription. Android: USE_BIOMETRIC permission + FlutterFragmentActivity.
class BiometricService {
  BiometricService(this._auth, this._storage, {String? Function()? currentUserId}) : _currentUserId = currentUserId;
  final LocalAuthentication _auth;
  final FlutterSecureStorage _storage;
  final String? Function()? _currentUserId;
  static const _enabledKey = 'cleer.biometric.enabled';
  static const _ownerKey = 'cleer.biometric.owner';

  Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    try {
      return await _auth.canCheckBiometrics && (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false; // No sensor or no platform support counts as unavailable.
    }
  }

  Future<bool> isEnabled() async => (await _storage.read(key: _enabledKey)) == 'true';

  Future<void> setEnabled(bool v) async {
    await _storage.write(key: _enabledKey, value: '$v');
    final owner = v ? _currentUserId?.call() : null;
    owner == null ? await _storage.delete(key: _ownerKey) : await _storage.write(key: _ownerKey, value: owner);
  }

  /// Quick unlock belongs to the account that turned it on. When a different account signs in on this device it is
  /// switched off, so nobody has to pass another person's fingerprint. Returns true when it was switched off.
  Future<bool> releaseIfNotOwner(String userId) async {
    final owner = await _storage.read(key: _ownerKey);
    if (owner == null || owner == userId || !await isEnabled()) return false;
    await setEnabled(false);
    return true;
  }

  /// Returns true when the user passes the biometric prompt.
  /// The Cognito session itself stays in Amplify's secure store — this only gates access to it.
  Future<bool> unlock({String reason = 'Unlock Cleer'}) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true),
      );
    } catch (_) {
      return false; // A locked-out or missing sensor stays locked; the screen offers password sign-in.
    }
  }
}

@Riverpod(keepAlive: true)
BiometricService biometricService(Ref ref) =>
    BiometricService(
      LocalAuthentication(),
      const FlutterSecureStorage(),
      currentUserId: () => ref.read(authUseCaseProvider).value?.currentUserAuthIdentity?.userId,
    );

@riverpod
Future<bool> biometricEnabled(Ref ref) => ref.watch(biometricServiceProvider).isEnabled();
