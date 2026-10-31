import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/use_cases/push/push_notification_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/home/home/view_model/notification_permission_view_model.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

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
      (PhosphorIcons.bank(), tr.addAPayoutBank, tr.neededBeforeAnyoneCanPayYou, hasBank, () => PayoutDestinationRoute().push(context)),
      (PhosphorIcons.bellRinging(), tr.turnOnNotifications, tr.knowTheMomentFundsLandOr, notificationsOn,
          () => ref.read(notificationPermissionViewModelProvider.notifier).requestPermissions()),
      (PhosphorIcons.envelopeSimple(), tr.verifyYourEmail, tr.adds5ToYourTrustScore, emailOk,
          () => (user?.email == null ? AddEmailRoute() : VerifyEmailRoute()).push(context)),
    ];
    final done = items.where((i) => i.$4).length;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.color.white,
        border: Border.all(color: context.color.outline),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(children: [
            Row(children: [
              Expanded(child: Text(tr.finishSettingUp, style: context.typo.titleSmall)),
              Text(tr.of3('${done}'), style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
            ]),
            const Gap(8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: done / 3,
                minHeight: 4,
                backgroundColor: context.color.grayComponent,
                color: context.color.green700,
              ),
            ),
          ]),
        ),
        for (final i in items)
          InkWell(
            onTap: i.$4 ? null : i.$5,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: context.color.grayComponent))),
              child: Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i.$4 ? context.color.successLight : context.color.infoLight,
                  ),
                  child: Center(
                    child: PhosphorIcon(i.$4 ? PhosphorIcons.check(PhosphorIconsStyle.bold) : i.$1,
                        size: 18, color: i.$4 ? context.color.success : context.color.secondary),
                  ),
                ),
                const Gap(12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i.$2,
                        style: context.typo.titleSmall.copyWith(decoration: i.$4 ? TextDecoration.lineThrough : null)),
                    const Gap(2),
                    Text(i.$4 ? tr.done : i.$3, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                  ]),
                ),
                PhosphorIcon(
                  i.$4 ? PhosphorIcons.checkCircle(PhosphorIconsStyle.fill) : PhosphorIcons.caretRight(PhosphorIconsStyle.bold),
                  size: 16,
                  color: i.$4 ? context.color.green700 : context.color.grey300,
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}
