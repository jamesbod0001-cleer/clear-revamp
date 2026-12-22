import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';

class DeviceInventory {
  const DeviceInventory(this.devices, this.currentId);
  final List<AuthDevice> devices;
  final String? currentId;
}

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
  Future<DeviceInventory> load() async {
    final devices = await Amplify.Auth.fetchDevices();
    // This device may not be known to the sign-in service by a key of its own (an older sign-in, or a browser that
    // cleared its storage). The list must still show: only "This phone" can't be marked.
    String? currentId;
    try {
      currentId = (await Amplify.Auth.fetchCurrentDevice()).id;
    } catch (_) {
      currentId = null;
    }
    return DeviceInventory(devices, currentId);
  }

  /// Signs that device out: its sign-in can no longer be renewed, so it stops working when its current hour runs out.
  Future<void> forget(AuthDevice device) => Amplify.Auth.forgetDevice(device);
  Future<void> rememberCurrent() => Amplify.Auth.rememberDevice();

  /// Signs this phone out and forgets it, for someone who says the account is not theirs to be in.
  Future<void> leaveThisDevice() async {
    try {
      await Amplify.Auth.forgetDevice();
    } catch (_) {
      // Signing out below still ends this phone's session.
    }
    await Amplify.Auth.signOut();
  }

  /// Signs every other device out (as Signed-in devices → "Sign out all other devices"); this one stays signed in.
  /// Returns how many were signed out.
  Future<int> signOutOthers() async {
    final inventory = await load();
    // Without knowing which device is this one, none is signed out: it could be this one.
    if (inventory.currentId == null) return 0;
    var n = 0;
    for (final d in inventory.devices) {
      if (d.id == inventory.currentId) continue;
      await forget(d);
      n++;
    }
    return n;
  }

  Future<void> signOutEverywhere() async {
    final result = await Amplify.Auth.signOut(options: const SignOutOptions(globalSignOut: true));
    if (result is! CognitoCompleteSignOut) throw StateError('Could not confirm sign-out on every device. Try again.');
  }
}

final deviceManagementServiceProvider = Provider((_) => DeviceManagementService());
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
