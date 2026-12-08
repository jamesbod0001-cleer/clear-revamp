import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/services/device_management_service.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

class SignedInDevicesScreen extends HookConsumerWidget {
  const SignedInDevicesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inventory = ref.watch(deviceInventoryProvider);
    final busy = useState(false);
    Future<void> act(Future<void> Function() action) async {
      if (busy.value) return;
      busy.value = true;
      try { await action(); ref.invalidate(deviceInventoryProvider); }
      catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))); }
      finally { if (context.mounted) busy.value = false; }
    }
    Future<bool> confirm(String message) async => await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: Text(tr.signedInDevices), content: Text(message), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr.cancel)),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr.continueText))])) ?? false;
    return Scaffold(appBar: AppBar(title: Text(tr.signedInDevices)), body: inventory.when(
      loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
      error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(failureText(e)), const SizedBox(height: 12), TextButton(onPressed: () => ref.invalidate(deviceInventoryProvider), child: Text(tr.tryAgain)),
      ]))),
      data: (data) => RefreshIndicator(onRefresh: () async { ref.invalidate(deviceInventoryProvider); await ref.read(deviceInventoryProvider.future); }, child: ListView(padding: const EdgeInsets.all(20), children: [
        Text(tr.deviceTrackingExplanation), const SizedBox(height: 16),
        if (data.devices.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text(tr.noTrackedDevices)),
        for (final device in data.devices) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.devices),
          title: Text(device.name ?? tr.unnamedDevice),
          subtitle: Text('${device.id == data.currentId ? tr.thisDevice : ''}${device.toJson()['lastAuthenticatedDate'] is int ? '\n${DateFormat.yMMMd().add_jm().format(DateTime.fromMillisecondsSinceEpoch(device.toJson()['lastAuthenticatedDate'] as int))}' : ''}'),
          trailing: SizedBox(width: 112, child: TextButton(onPressed: busy.value ? null : () => guestGuard(context, ref, () async {
            if (await confirm(tr.forgetDeviceExplanation)) await act(() => ref.read(deviceManagementServiceProvider).forget(device));
          }), child: Text(tr.forgetDevice)))),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: busy.value ? null : () => guestGuard(context, ref, () => act(ref.read(deviceManagementServiceProvider).rememberCurrent)), child: Text(tr.rememberThisDevice)),
        const SizedBox(height: 12),
        FilledButton(onPressed: busy.value ? null : () => guestGuard(context, ref, () async {
          if (await confirm(tr.signOutEverywhereExplanation)) await act(ref.read(deviceManagementServiceProvider).signOutEverywhere);
        }), child: Text(tr.signOutEverywhere)),
        if (busy.value) const LinearProgressIndicator(),
      ])),
    ));
  }
}
