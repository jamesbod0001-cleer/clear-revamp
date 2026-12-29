import 'package:amplify_flutter/amplify_flutter.dart' show AuthDevice;
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/services/device_management_service.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/home/home/widgets/home_returning.dart' show agoText;
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A browser or a computer rather than a phone, going by the name the sign-in service holds for the device.
bool looksLikeBrowser(String? name) => RegExp(r'chrome|safari|firefox|edge|opera|windows|mac|linux|browser', caseSensitive: false).hasMatch(name ?? '');

/// Sec-Devices: the devices signed in to this account. Each other device can be signed out, or every sign-in at once
/// (this phone's too, which then signs in again).
/// Signing a device out stops its sign-in being renewed; that device signs itself out the next time Cleer is opened
/// on it, or within minutes if it is open (domain/services/session_guard.dart); the page says so. No
/// place is shown: the app does not know one.
class SignedInDevicesScreen extends HookConsumerWidget {
  const SignedInDevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inventory = ref.watch(deviceInventoryProvider);
    final busy = useState(false);
    // Devices signed out on this visit stay on the page, marked, so it is plain what was done.
    final signedOut = useState<List<AuthDevice>>(const []);
    final now = DateTime.now();

    Future<void> act(Future<void> Function() action) async {
      if (busy.value) return;
      busy.value = true;
      try {
        await action();
        ref.invalidate(deviceInventoryProvider);
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> signOut(AuthDevice device) => act(() async {
          await ref.read(deviceManagementServiceProvider).forget(device);
          signedOut.value = [...signedOut.value, device];
        });

    Widget row(AuthDevice device, {required bool current, required bool out}) {
      final last = deviceFacts(device).lastUsed;
      // The sign-in service's own name, else the one the phone sent when it signed in.
      final name = inventory.value?.nameOf(device) ?? device.name;
      final sub = current ? tr.devActiveNow : last == null ? null : agoText(last, now);
      return Padding(
        key: Key('device-${device.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            PhosphorIcon(looksLikeBrowser(name) ? PhosphorIconsDuotone.globe : PhosphorIconsDuotone.deviceMobile, size: 24, color: AppColors.brandDeep),
            const Gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name ?? tr.unnamedDevice, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  if (sub != null) Text(sub, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, fontWeight: FontWeight.w500, color: AppColors.grey600)),
                ],
              ),
            ),
            const Gap(8),
            if (current)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(20)),
                child: Text(tr.devThisPhone, style: context.typo.labelSmall.copyWith(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.success)),
              )
            else
              OutlinedButton(
                key: Key('device-sign-out-${device.id}'),
                onPressed: out || busy.value ? null : () => guestGuard(context, ref, () => signOut(device)),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.errorLight),
                  shape: const StadiumBorder(),
                ),
                child: Text(out ? tr.devSignedOut : tr.devSignOut, style: context.typo.labelMedium.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: out ? AppColors.grey600 : AppColors.error)),
              ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(tr.signedInDevices), backgroundColor: AppColors.background),
      body: inventory.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(failureText(e)),
              const Gap(12),
              TextButton(onPressed: () => ref.invalidate(deviceInventoryProvider), child: Text(tr.tryAgain)),
            ]),
          ),
        ),
        data: (data) {
          final here = [for (final d in data.devices) if (d.id == data.currentId) d];
          final others = [for (final d in data.devices) if (d.id != data.currentId) d];
          final gone = [for (final d in signedOut.value) if (!data.devices.any((x) => x.id == d.id)) d];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(deviceInventoryProvider);
                    await ref.read(deviceInventoryProvider.future);
                  },
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                    children: [
                      Text(tr.devIntro, style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.grey800)),
                      const Gap(16),
                      if (data.devices.isEmpty && gone.isEmpty)
                        Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text(tr.noTrackedDevices))
                      else
                        KitCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (final (i, (device, current, out)) in [
                                for (final d in here) (d, true, false),
                                for (final d in others) (d, false, false),
                                for (final d in gone) (d, false, true),
                              ].indexed) ...[
                                if (i > 0) const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                                row(device, current: current, out: out),
                              ],
                            ],
                          ),
                        ),
                      const Gap(14),
                      KitNote(key: const Key('devices-note'), text: tr.devNote, icon: PhosphorIconsFill.shieldCheck, caution: true),
                    ],
                  ),
                ),
              ),
              if (busy.value) const LinearProgressIndicator(),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                child: SizedBox(
                  height: 48,
                  child: TextButton(
                    key: const Key('devices-sign-out-others'),
                    // Never greyed out for an empty list: a browser, or a phone that never kept its device, is signed
                    // in without being listed here, and this is the only way to reach it.
                    onPressed: busy.value ? null : () => guestGuard(context, ref, () => signOutEverywhere(context, ref, act)),
                    child: Text(
                      tr.devSignOutOthers,
                      style: context.typo.labelLarge.copyWith(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.error),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The sign-in service can end every sign-in only all at once (DeviceManagementService.signOutEverywhere), so this
/// phone is signed out too. The person is asked first, and told they sign in again.
Future<void> signOutEverywhere(BuildContext context, WidgetRef ref, Future<void> Function(Future<void> Function()) act) async {
  final sure = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(tr.devSignOutOthers),
      content: Text(tr.devSignOutAllConfirm),
      actions: [
        TextButton(key: const Key('devices-sign-out-cancel'), onPressed: () => Navigator.pop(d, false), child: Text(tr.cancel)),
        TextButton(
          key: const Key('devices-sign-out-confirm'),
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          onPressed: () => Navigator.pop(d, true),
          child: Text(tr.signOutEverywhere),
        ),
      ],
    ),
  );
  if (sure != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  await act(() async {
    await ref.read(deviceManagementServiceProvider).signOutEverywhere();
    messenger?.showSnackBar(SnackBar(content: Text(tr.devSignedOutEverywhere)));
  });
}
