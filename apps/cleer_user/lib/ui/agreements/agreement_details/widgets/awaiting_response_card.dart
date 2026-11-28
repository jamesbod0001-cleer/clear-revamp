import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Lets the waiting participant remind the party whose action is outstanding.
/// [onSendReminder] should call the new sendAgreementReminder mutation (see HANDOFF.md).
class AwaitingResponseCard extends HookWidget {
  const AwaitingResponseCard({
    super.key,
    required this.agreement,
    required this.counterpartyName,
    required this.onSendReminder,
    this.lastReminderAt,
  });

  final Agreement agreement;
  final String counterpartyName;
  final Future<void> Function() onSendReminder;
  final DateTime? lastReminderAt;

  static const cooldown = Duration(hours: 12);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final sending = useState(false);
    final sentAt = useState<DateTime?>(lastReminderAt);
    final canRemind = sentAt.value == null || DateTime.now().difference(sentAt.value!) > cooldown;

    final sentAgo = agreement.createdAt == null
        ? ''
        : l10n.sentRelative(DateFormat('d MMM, h:mm a').format(agreement.createdAt!));

    return Container(
      padding: EdgeInsets.all(Dimens.padding.p16),
      decoration: BoxDecoration(
        color: AppColors.cFFFBF6EF,
        border: Border.all(color: context.color.warningLight),
        borderRadius: BorderRadius.circular(Dimens.radius.r12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.waitingForName(counterpartyName),
              style: context.typo.titleSmall.copyWith(color: context.color.warning)),
          Gap(Dimens.spacing.sp4),
          Text(sentAgo, style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
          Gap(Dimens.spacing.sp12),
          Row(
            spacing: Dimens.spacing.sp8,
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: context.color.secondary,
                    foregroundColor: context.color.white,
                    minimumSize: Size(0, Dimens.size.s44),
                  ),
                  onPressed: !canRemind || sending.value
                      ? null
                      : () async {
                          sending.value = true;
                          try {
                            await onSendReminder();
                            if (context.mounted) {
                              sentAt.value = DateTime.now();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(l10n.reminderSentTo(counterpartyName))),
                              );
                            }
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(failureText(error))),
                              );
                            }
                          } finally {
                            if (context.mounted) sending.value = false;
                          }
                        },
                  icon: PhosphorIcon(PhosphorIconsBold.bellRinging, size: Dimens.size.s18),
                  label: Text(canRemind ? l10n.sendReminder : l10n.reminderSent),
                ),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: Size(0, Dimens.size.s44)),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: agreement.shareLink));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.linkCopied)));
                    }
                  },
                  icon: PhosphorIcon(PhosphorIconsBold.link, size: Dimens.size.s18),
                  label: Text(l10n.copyLink),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
