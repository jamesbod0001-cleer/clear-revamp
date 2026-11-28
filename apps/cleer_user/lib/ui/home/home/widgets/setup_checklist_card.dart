import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/home/home/view_model/notification_permission_view_model.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// New-user setup (gap 14). Used on RegistrationSuccessScreen and on Home
/// until all three are done. Notification state: wire [notificationsOn] to your
/// push use case (e.g. a permissionStatus getter) — defaults to false.
class SetupChecklistCard extends ConsumerWidget {
  const SetupChecklistCard({super.key, this.notificationsOn = false});
  final bool notificationsOn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProfileProvider).value;
    final hasBank = (ref.watch(userPayoutDestinationsProvider).value ?? const []).isNotEmpty;
    final emailOk = user?.isEmailVerified == true;
    final items = [
      (PhosphorIconsRegular.bank, tr.addAPayoutBank, tr.neededBeforeAnyoneCanPayYou, hasBank, () => PayoutDestinationRoute().push(context)),
      (PhosphorIconsRegular.bellRinging, tr.turnOnNotifications, tr.knowTheMomentFundsLandOr, notificationsOn,
          () => ref.read(notificationPermissionViewModelProvider.notifier).requestPermissions()),
      (PhosphorIconsRegular.envelopeSimple, tr.verifyYourEmail, tr.adds5ToYourTrustScore, emailOk,
          () => (user?.email == null ? AddEmailRoute() : VerifyEmailRoute()).push(context)),
    ];
    final done = items.where((i) => i.$4).length;

    TextStyle t(double size, FontWeight w, Color c) => context.typo.bodyMedium.copyWith(fontSize: size, fontWeight: w, color: c, height: 1.3);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(tr.finishSettingUp, style: t(15, FontWeight.w600, const Color(0xFF1C211C)))),
        Text(tr.of3('$done'), style: t(13, FontWeight.w400, const Color(0xFF6D716D))),
      ]),
      const Gap(12),
      Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE6E8EB))),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (n, i) in items.indexed) ...[
            if (n > 0) const Divider(height: 1, thickness: 1, color: Color(0xFFF0F1F3)),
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
                      color: i.$4 ? const Color(0xFFEEFDF3) : const Color(0xFFEBF1FC),
                    ),
                    child: Center(
                      child: PhosphorIcon(i.$4 ? PhosphorIconsBold.check : i.$1,
                          size: 20, color: i.$4 ? const Color(0xFF005833) : const Color(0xFF030551)),
                    ),
                  ),
                  const Gap(12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(i.$2,
                          style: t(14, FontWeight.w600, const Color(0xFF1C211C))
                              .copyWith(decoration: i.$4 ? TextDecoration.lineThrough : null)),
                      const Gap(2),
                      Text(i.$4 ? tr.done : i.$3, style: t(12, FontWeight.w400, const Color(0xFF6D716D))),
                    ]),
                  ),
                  const Gap(12),
                  PhosphorIcon(
                    i.$4 ? PhosphorIconsFill.checkCircle : PhosphorIconsBold.caretRight,
                    size: 16,
                    color: i.$4 ? const Color(0xFF3B935C) : const Color(0xFFB3B5B3),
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
