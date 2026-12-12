import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/domain/use_cases/push/push_notification_use_case.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/home/home/view_model/notification_permission_view_model.dart';
import 'package:cleer_core/cleer_core.dart' show PushNotificationPermissionStatus;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Push alerts need the phone app; a browser has no device to send them to.
final pushSupportedProvider = Provider<bool>((ref) => !kIsWeb);

/// Asks the phone to allow Cleer's push alerts and says whether it did. A switch that turns push on calls this first:
/// the preference alone sends nothing if the phone itself has not allowed alerts.
final pushPermissionAskerProvider = Provider<Future<bool> Function()>((ref) => () async {
      final push = ref.read(pushNotificationUseCaseProvider.notifier);
      if (await push.getPermissionStatus() == PushNotificationPermissionStatus.granted) return true;
      await push.requestPermissions();
      return await push.getPermissionStatus() == PushNotificationPermissionStatus.granted;
    });

/// Whether this phone has allowed push alerts.
final pushPermissionGrantedProvider = FutureProvider.autoDispose<bool>((ref) async {
  // Alerts are often allowed in the phone's own Settings, outside the app: ask again when the person comes back.
  final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(lifecycle.dispose);
  return await ref.read(pushNotificationUseCaseProvider.notifier).getPermissionStatus() == PushNotificationPermissionStatus.granted;
});

/// New-user setup (gap 14). Used on RegistrationSuccessScreen and on Home
/// until all three are done.
class SetupChecklistCard extends ConsumerWidget {
  const SetupChecklistCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProfileProvider).value;
    final hasBank = (ref.watch(userPayoutDestinationsProvider).value ?? const []).isNotEmpty;
    final emailOk = user?.isEmailVerified == true;
    final pushSupported = ref.watch(pushSupportedProvider);
    // In a browser the step is done once updates reach the customer another way: by email or SMS.
    final channels = pushSupported ? null : ref.watch(notificationSettingsProvider).value;
    final notificationsOn = pushSupported
        ? ref.watch(pushPermissionGrantedProvider).value ?? false
        : ['email', 'sms'].any((c) => channels?.preferences[c] == true && channels?.available[c] == true);
    Future<void> turnOnNotifications() async {
      if (!pushSupported) {
        await ManageNotificationsRoute().push(context);
        if (context.mounted) ref.invalidate(notificationSettingsProvider);
        return;
      }
      await ref.read(notificationPermissionViewModelProvider.notifier).requestPermissions();
      if (context.mounted) ref.invalidate(pushPermissionGrantedProvider);
    }

    final items = [
      (PhosphorIconsRegular.bank, tr.addAPayoutBank, tr.neededBeforeAnyoneCanPayYou, hasBank, () => PayoutDestinationRoute().push(context)),
      (PhosphorIconsRegular.bellRinging, pushSupported ? tr.turnOnNotifications : tr.setupGetUpdatesTitle,
          pushSupported ? tr.knowTheMomentFundsLandOr : tr.setupGetUpdatesSub, notificationsOn, turnOnNotifications),
      (PhosphorIconsRegular.envelopeSimple, tr.verifyYourEmail, tr.adds5ToYourTrustScore, emailOk,
          () => (user?.email == null ? AddEmailRoute() : VerifyEmailRoute()).push(context)),
    ];
    final done = items.where((i) => i.$4).length;

    TextStyle t(double size, FontWeight w, Color c) => context.typo.bodyMedium.copyWith(fontSize: size, fontWeight: w, color: c, height: 1.3);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(tr.finishSettingUp, style: t(15, FontWeight.w600, AppColors.grey1000))),
        Text(tr.of3('$done'), style: t(13, FontWeight.w400, AppColors.grey600)),
      ]),
      const Gap(12),
      Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: AppColors.border)),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (n, i) in items.indexed) ...[
            if (n > 0) const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
            InkWell(
              onTap: i.$4 ? null : i.$5,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: i.$4 ? AppColors.successLight : AppColors.brandTint,
                    ),
                    child: Center(
                      child: PhosphorIcon(i.$4 ? PhosphorIconsBold.check : i.$1,
                          size: 20, color: i.$4 ? AppColors.success : AppColors.brandDeep),
                    ),
                  ),
                  const Gap(12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(i.$2,
                          style: t(14, FontWeight.w600, AppColors.grey1000)
                              .copyWith(decoration: i.$4 ? TextDecoration.lineThrough : null)),
                      const Gap(2),
                      Text(i.$4 ? tr.done : i.$3, style: t(12, FontWeight.w400, AppColors.grey600)),
                    ]),
                  ),
                  const Gap(12),
                  PhosphorIcon(
                    i.$4 ? PhosphorIconsFill.checkCircle : PhosphorIconsBold.caretRight,
                    size: 16,
                    color: i.$4 ? AppColors.green700 : AppColors.grey300,
                  ),
                ]),
              ),
            ),
          ],
        ]),
      ),
    ]);
  }
}
