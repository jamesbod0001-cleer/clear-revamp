import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_api/cleer_api.dart' show kycRepositoryProvider;

class DeviceInventory {
  const DeviceInventory(this.devices, this.currentId, [this.labels = const {}]);
  final List<AuthDevice> devices;
  final String? currentId;

  /// The names the phones sent when they signed in, by device id (amplify/functions/shared/device-labels.ts).
  final Map<String, String> labels;

  /// The device's name: the sign-in service's own, else the label the phone sent. Null when there is neither.
  String? nameOf(AuthDevice device) => device.name ?? labels[device.id];
}

/// Asks Cleer's account service (the `accountAction` mutation). Null where it isn't wired, as in tests.
typedef AccountActionCall = Future<Map<String, dynamic>> Function(String action, Map<String, dynamic> payload);

/// What the sign-in service knows of one device beyond its name: when it was first and last used, and whether the
/// account's owner has confirmed it as theirs. Each is null when the service did not say.
typedef DeviceFacts = ({DateTime? firstUsed, DateTime? lastUsed, bool? confirmed});

DeviceFacts deviceFacts(AuthDevice device) {
  Map<String, Object?> json;
  try {
    json = device.toJson();
  } catch (_) {
    json = const {};
  }
  DateTime? at(Object? ms) => ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  final attributes = json['attributes'];
  final status = attributes is Map ? attributes['dev:device_remembered_status'] : null;
  return (
    firstUsed: at(json['createdDate']),
    lastUsed: at(json['lastAuthenticatedDate']),
    confirmed: status == 'remembered' ? true : status == 'not_remembered' ? false : null,
  );
}

class DeviceManagementService {
  DeviceManagementService({this.accountAction, this.signOutHere});
  final AccountActionCall? accountAction;

  /// Signs this phone out the way the app's own "Log out" does. Null in tests.
  final Future<void> Function()? signOutHere;

  Future<DeviceInventory> load() async {
    final devices = await Amplify.Auth.fetchDevices();
    // "This phone" is the device named in this sign-in's own token: the one Cleer's server sees and the alerts and
    // account lock go by. The key Amplify keeps on the phone can be left over from another account signed in with the
    // same number, which the sign-in service then says it can't find, so it is only asked when the token names none.
    // The list must still show either way: only "This phone" can't be marked.
    String? currentId = await _tokenDeviceKey();
    if (currentId == null) {
      try {
        currentId = (await Amplify.Auth.fetchCurrentDevice()).id;
      } catch (_) {
        currentId = null;
      }
    }
    return DeviceInventory(devices, currentId, await _labels());
  }

  /// The labels the account's phones sent when they signed in. Empty when they can't be read: names are a nicety.
  Future<Map<String, String>> _labels() async {
    final call = accountAction;
    if (call == null) return const {};
    try {
      final labels = (await call('deviceLabels', const {}))['labels'];
      if (labels is! Map) return const {};
      return {for (final e in labels.entries) if (e.value is String) '${e.key}': e.value as String};
    } catch (_) {
      return const {};
    }
  }

  Future<String?> _tokenDeviceKey() async {
    try {
      final session = await Amplify.Auth.fetchAuthSession();
      if (session is! CognitoAuthSession) return null;
      final key = session.userPoolTokensResult.value.accessToken.claims.customClaims['device_key'];
      return key is String && key.isNotEmpty ? key : null;
    } catch (_) {
      return null;
    }
  }

  /// Signs that device out: its sign-in can no longer be renewed, so it stops working when its current hour runs out.
  Future<void> forget(AuthDevice device) => Amplify.Auth.forgetDevice(device);
  /// "This is my phone". Asked of the server first, which marks the device named in this sign-in's token: the key
  /// Amplify keeps on the phone can be left over from another account signed in with the same number. Amplify's own
  /// call is the fallback when the server can't be asked.
  Future<void> rememberCurrent() async {
    final call = accountAction;
    if (call != null) {
      try {
        await call('rememberThisDevice', const {});
        return;
      } catch (_) {
        // Fall through to the phone's own record.
      }
    }
    await Amplify.Auth.rememberDevice();
  }

  /// Signs this phone out and forgets it, for someone who says the account is not theirs to be in.
  Future<void> leaveThisDevice() async {
    try {
      await Amplify.Auth.forgetDevice();
    } catch (_) {
      // Signing out below still ends this phone's session.
    }
    await Amplify.Auth.signOut();
  }

  /// "Sign out of all other devices", from Signed-in devices or after a password change. Forgetting the listed devices
  /// one by one missed any sign-in that has no device of its own (a browser, or a phone that never kept its device), so
  /// those stayed signed in. The sign-in service can only end every sign-in at once, so this phone is signed out too and
  /// the person signs in again here. The other listed devices are forgotten first so the list is clean afterwards; that
  /// is only tidying, and a failure there doesn't stop the sign-out.
  Future<void> signOutEverywhere() async {
    try {
      final inventory = await load();
      // Never this phone: forgetting it would make it a new phone to the account on the next sign-in.
      if (inventory.currentId != null) {
        for (final d in inventory.devices) {
          if (d.id == inventory.currentId) continue;
          try {
            await forget(d);
          } catch (_) {}
        }
      }
    } catch (_) {}
    final call = accountAction;
    if (call == null) {
      final result = await Amplify.Auth.signOut(options: const SignOutOptions(globalSignOut: true));
      if (result is! CognitoCompleteSignOut) throw StateError('Could not confirm sign-out on every device. Try again.');
      return;
    }
    await call('signOutEverywhere', const {});
    // This phone's sign-in has just ended with the rest: sign out here the usual way, so the app shows the sign-in page.
    final here = signOutHere;
    if (here != null) {
      await here();
    } else {
      await Amplify.Auth.signOut();
    }
  }
}

final deviceManagementServiceProvider = Provider(
  (ref) => DeviceManagementService(
    accountAction: (action, payload) async => (await ref.read(kycRepositoryProvider).accountAction(action, payload)).getOrThrow(),
    signOutHere: () async {
      final result = await ref.read(authUseCaseProvider.notifier).signOut();
      if (result.isError()) await Amplify.Auth.signOut();
    },
  ),
);
final deviceInventoryProvider = FutureProvider.autoDispose<DeviceInventory>((ref) async {
  if (ref.watch(guestModeProvider)) return const DeviceInventory([], null);
  return ref.watch(deviceManagementServiceProvider).load();
});

/// Whether this phone is new to the account. [ask] is this device when the account has been used on another device
/// before and this one has not been confirmed: the person is asked "Is this your phone?". [confirmed] is true once
/// the sign-in service holds it as confirmed.
typedef NewDeviceCheck = ({AuthDevice? ask, bool confirmed});

/// The first device an account is ever used on is its owner's: it is confirmed without asking. When the sign-in
/// service can't say (no device tracking on this platform, or it can't be reached), nobody is asked.
final newDeviceProvider = FutureProvider.autoDispose<NewDeviceCheck>((ref) async {
  const NewDeviceCheck nothing = (ask: null, confirmed: false);
  if (ref.watch(guestModeProvider)) return nothing;
  final service = ref.watch(deviceManagementServiceProvider);
  final DeviceInventory inventory;
  try {
    inventory = await service.load();
  } catch (_) {
    return nothing;
  }
  final current = inventory.devices.where((d) => d.id == inventory.currentId).firstOrNull;
  if (current == null) return nothing;
  final confirmed = deviceFacts(current).confirmed;
  if (confirmed == true) return (ask: null, confirmed: true);
  if (confirmed == null) return nothing;
  if (inventory.devices.length < 2) {
    try {
      await service.rememberCurrent();
      return (ask: null, confirmed: true);
    } catch (_) {
      return nothing;
    }
  }
  return (ask: current, confirmed: false);
});

/// Whether "Is this your phone?" has been shown since the app was opened, so it is shown once, not on every visit Home.
class NewDeviceAsked extends Notifier<bool> {
  @override
  bool build() => false;
  void done() => state = true;
}

final newDeviceAskedProvider = NotifierProvider<NewDeviceAsked, bool>(NewDeviceAsked.new);
