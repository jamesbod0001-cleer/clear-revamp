import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/activity/unread_activity_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Gap 02 — Activity was only a tab on tablet/desktop. On mobile this bell
/// sits in the Home app bar and pushes the existing ActivityTimelineRoute.
class ActivityBellButton extends ConsumerWidget {
  const ActivityBellButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadActivityCountProvider);
    return Semantics(
      button: true,
      label: unread > 0 ? tr.activityUnread('${unread}') : tr.activity,
      child: InkResponse(
        onTap: () => const ActivityTimelineRoute().push(context),
        radius: 24,
        child: SizedBox.square(
          dimension: Dimens.size.s44,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: context.color.white,
                border: Border.all(color: AppColors.border),
              ),
              child: const Center(child: PhosphorIcon(PhosphorIconsRegular.bell, size: 21, color: AppColors.grey1000)),
            ),
            if (unread > 0)
              Positioned(
                top: -4,
                right: -4,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 18),
                  height: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: context.color.error,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: context.color.background, width: 2),
                  ),
                  child: Text(unread > 9 ? '9+' : '$unread',
                      style: context.typo.bodySmall.copyWith(color: context.color.white, fontSize: 10, height: 1)),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
