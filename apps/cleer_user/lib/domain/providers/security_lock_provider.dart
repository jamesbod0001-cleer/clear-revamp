import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show paymentConfigurationProvider;
import 'package:cleer_api/cleer_api.dart' show amplifyAPIProvider, kycRepositoryProvider, sendIdentityProof;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Edge-ID-Takeover: the lock the server puts on an account when a payout bank change is tried from a phone the
/// account has only just been used on (amplify/functions/shared/takeover-lock.ts). The server has it switched off
/// until it has been rehearsed; while it is off the app never asks and nothing here shows.
class SecurityLock {
  const SecurityLock({this.locked = false, this.lockedAt, this.deviceName, this.tried, this.thisDevice = false, this.needsIdCheck = false});

  factory SecurityLock.fromJson(Map<String, dynamic> j) => SecurityLock(
        locked: j['locked'] == true,
        lockedAt: DateTime.tryParse('${j['lockedAt'] ?? ''}'),
        deviceName: j['deviceName'] as String?,
        tried: j['tried'] as String?,
        thisDevice: j['thisDevice'] == true,
        needsIdCheck: j['needsIdCheck'] == true,
      );

  static const none = SecurityLock();

  final bool locked;
  final DateTime? lockedAt;
  final String? deviceName, tried;

  /// The phone asking is the one that set the lock off (or can't be told apart from it). The password is not
  /// enough there: only a selfie that matches the account's ID unlocks.
  final bool thisDevice;

  /// Not locked: the bank change came from a phone the server can't identify, which may be the owner's own with
  /// device tracking broken. The account's ID and a selfie let this one change through (purpose BANK_CHANGE).
  final bool needsIdCheck;
}

/// Whether the server has the lock switched on. False when that can't be read.
final takeoverLockEnabledProvider = FutureProvider.autoDispose<bool>((ref) async {
  if (ref.watch(guestModeProvider)) return false;
  try {
    return (await ref.watch(paymentConfigurationProvider.future))['takeoverLockEnabled'] == true;
  } catch (_) {
    return false;
  }
});

/// The lock on this account, if any.
final securityLockProvider = FutureProvider.autoDispose<SecurityLock>((ref) async {
  if (!await ref.watch(takeoverLockEnabledProvider.future)) return SecurityLock.none;
  return SecurityLock.fromJson((await ref.read(kycRepositoryProvider).accountAction('securityLock', const {})).getOrThrow());
});

/// What the lock pages ask of the server. Each throws with the server's sentence when it refuses.
class SecurityLockActions {
  SecurityLockActions(this._ref);
  final Ref _ref;

  Future<Map<String, dynamic>> _act(String action, Map<String, dynamic> payload) async =>
      (await _ref.read(kycRepositoryProvider).accountAction(action, payload)).getOrThrow();

  /// Asked before a payout bank is added. The lock to show when the change is refused, or null to carry on. Not
  /// asked while the server has the feature switched off. When the answer can't be had (the switch can't be read, or
  /// the server can't be asked), this throws: the bank is not added on a guess. The server asks again when the bank
  /// is saved, so this only lets the app show the lock or the ID check first.
  Future<SecurityLock?> guardBankChange() async {
    if (_ref.read(guestModeProvider)) return null;
    bool? switchedOn;
    try {
      switchedOn = (await _ref.read(paymentConfigurationProvider.future))['takeoverLockEnabled'] == true;
    } catch (_) {
      switchedOn = null; // unknown: ask the server, which answers "allowed" while the feature is off
    }
    if (switchedOn == false) return null;
    final r = await _act('bankChangeGuard', const {});
    return r['allowed'] == false ? SecurityLock.fromJson(r) : null;
  }

  /// "It was me", from a phone the account has long used.
  Future<void> itWasMe(String password) => _act('lockItWasMe', {'password': password});

  /// "It wasn't me": a new password, every phone signed out, the new phone removed.
  Future<void> secure(String password, String newPassword) => _act('lockSecure', {'password': password, 'newPassword': newPassword});

  /// The account's own ID and a selfie. With [purpose] UNLOCK ("It was me", on the new phone) status VERIFIED lifts
  /// the lock; with BANK_CHANGE it lets the payout bank change through from a phone the server can't identify.
  Future<Map<String, dynamic>> proveByFace({required String number, required String idType, required String selfieKey, String purpose = 'UNLOCK'}) =>
      sendIdentityProof(_ref.read(amplifyAPIProvider), number: number, idType: idType, selfieKey: selfieKey, purpose: purpose);
}

final securityLockActionsProvider = Provider<SecurityLockActions>(SecurityLockActions.new);
