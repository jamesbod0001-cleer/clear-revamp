import 'package:amplify_flutter/amplify_flutter.dart' show AuthDevice;
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/services/device_management_service.dart';
import 'package:cleer/domain/services/money_check.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/home/reminders/reminders_screen.dart' show dayText;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Secure-Device, "Is this your phone?": shown once after signing in on a device the account has not been confirmed
/// on, when it has been used on another device before. Until the person confirms, paying and changing a bank on
/// this phone ask for the password ([AskBeforeMoney.holdForNewDevice]). No place is shown: the app does not know one.
///
/// "Yes" marks the device as theirs with the sign-in service. "This isn't me" signs this phone out and forgets it.
class NewDeviceScreen extends HookConsumerWidget {
  const NewDeviceScreen({super.key, required this.device});
  final AuthDevice device;

  static Future<void> open(BuildContext context, AuthDevice device) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => NewDeviceScreen(device: device)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final name = (device.name ?? '').trim();
    final at = deviceFacts(device).lastUsed ?? DateTime.now();

    Future<void> run(Future<void> Function() action) async {
      if (busy.value) return;
      busy.value = true;
      try {
        await action();
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Spacer(),
                  KitPageHead(
                    key: const Key('new-device-head'),
                    icon: PhosphorIconsDuotone.deviceMobile,
                    title: tr.newDevTitle,
                    body: name.isEmpty ? tr.newDevBodyUnnamed : tr.newDevBody(name),
                    caution: false,
                  ),
                  const Gap(18),
                  KitFacts(
                    key: const Key('new-device-facts'),
                    fontSize: 13,
                    facts: [
                      if (name.isNotEmpty) KitFact(tr.newDevDevice, name),
                      KitFact(tr.newDevTime, dayText(at, DateTime.now(), withTime: true)),
                    ],
                  ),
                  const Gap(18),
                  KitNote(key: const Key('new-device-note'), text: tr.newDevNote, icon: PhosphorIconsFill.lockSimple),
                  const Spacer(),
                  KitPrimaryButton(
                    key: const Key('new-device-yes'),
                    label: tr.newDevYes,
                    busy: busy.value,
                    onPressed: () => run(() async {
                      await ref.read(deviceManagementServiceProvider).rememberCurrent();
                      await ref.read(askBeforeMoneyProvider.notifier).holdForNewDevice(false);
                      ref.invalidate(newDeviceProvider);
                      if (context.mounted) Navigator.of(context).maybePop();
                    }),
                  ),
                  SizedBox(
                    height: 48,
                    child: TextButton(
                      key: const Key('new-device-no'),
                      onPressed: busy.value
                          ? null
                          : () => run(() async {
                                await ref.read(deviceManagementServiceProvider).leaveThisDevice();
                                if (!context.mounted) return;
                                // This page is closed first, so it can't be left standing over the log in page.
                                final router = GoRouter.of(context);
                                Navigator.of(context).pop();
                                router.go(LoginRoute().location);
                              }),
                      child: Text(tr.newDevNo, style: context.typo.labelLarge.copyWith(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.error)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Run once Home is on screen: on a phone that is new to the account, hold money moves behind the password and ask
/// "Is this your phone?". On a confirmed phone, lift any hold left from before.
Future<void> askAboutNewDevice(BuildContext context, WidgetRef ref) async {
  try {
    final check = await ref.read(newDeviceProvider.future);
    if (!context.mounted) return;
    final hold = ref.read(askBeforeMoneyProvider.notifier);
    final device = check.ask;
    if (device == null) {
      if (check.confirmed) await hold.holdForNewDevice(false);
      return;
    }
    await hold.holdForNewDevice(true);
    if (!context.mounted || ref.read(newDeviceAskedProvider)) return;
    ref.read(newDeviceAskedProvider.notifier).done();
    await NewDeviceScreen.open(context, device);
  } catch (_) {
    // Nothing to ask when this phone's settings or the sign-in service can't be read.
  }
}
