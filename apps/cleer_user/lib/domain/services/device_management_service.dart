import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';

class DeviceInventory {
  const DeviceInventory(this.devices, this.currentId);
  final List<AuthDevice> devices;
  final String? currentId;
}

class DeviceManagementService {
  Future<DeviceInventory> load() async {
    final devices = await Amplify.Auth.fetchDevices();
    final current = await Amplify.Auth.fetchCurrentDevice();
    return DeviceInventory(devices, current.id);
  }
  Future<void> forget(AuthDevice device) => Amplify.Auth.forgetDevice(device);
  Future<void> rememberCurrent() => Amplify.Auth.rememberDevice();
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
