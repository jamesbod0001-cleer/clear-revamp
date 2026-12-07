import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// The one "waiting" card on a deal: who it waits for, what happens next, a reminder, and (only for the person who
/// has to send it, while the other side hasn't opened it yet) one way to share the link, with a "copied" note.
/// [onSendReminder] calls the sendAgreementReminder mutation.
class AwaitingResponseCard extends HookWidget {
  const AwaitingResponseCard({
    super.key,
    required this.agreement,
    required this.counterpartyName,
    required this.onSendReminder,
    this.lastReminderAt,
    this.title,
    this.body,
    this.showShare = true,
  });

  final Agreement agreement;
  final String counterpartyName;
  final Future<void> Function() onSendReminder;
  final DateTime? lastReminderAt;
  /// Worded for the viewer (see [awaitingCardCopy]); a plain "Waiting for …" when null.
  final String? title, body;
  final bool showShare;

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
          Text(title ?? l10n.waitingForName(counterpartyName),
              style: context.typo.titleSmall.copyWith(color: context.color.warning)),
          if (body != null) ...[
            Gap(Dimens.spacing.sp4),
            Text(body!, style: context.typo.bodySmall.copyWith(color: context.color.grey800, height: 1.4)),
          ],
          Gap(Dimens.spacing.sp4),
          Text(sentAgo, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
          Gap(Dimens.spacing.sp12),
          Row(
            spacing: Dimens.spacing.sp8,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('send-reminder'),
                  style: OutlinedButton.styleFrom(minimumSize: Size(0, Dimens.size.s44)),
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
              if (showShare) Expanded(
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

/// Title, body and whether to offer the link, for the person waiting on a deal that is not paid yet.
/// [name] is the other person's name, or null when they haven't joined. [acceptedAt] comes from the server's
/// cancel options: on a buyer's offer it says whether a seller has already taken it, so the link is no longer needed.
(String, String, bool) awaitingCardCopy(Agreement a, {required String? me, required String? name, DateTime? acceptBy, DateTime? payBy, DateTime? acceptedAt}) {
  final when = DateFormat('EEE d MMM, h:mm a');
  final iMadeIt = (a.initiatorId ?? a.initiator?.id) == me;
  final iAmBuyer = (a.senderId ?? a.sender?.id) == me;
  final otherId = iAmBuyer ? (a.recipientId ?? a.recipient?.id) : (a.senderId ?? a.sender?.id);
  final otherJoined = otherId != null && (a.participants ?? const []).contains(otherId);
  final share = iMadeIt && (a.initiatorRole == InitiatorRole.sender ? acceptedAt == null : !otherJoined);
  final shareLine = share ? ' ${tr.awaitShareLine}' : '';
  if (a.status == AgreementStatus.awaitingRecipient) {
    final title = name == null ? tr.awaitAcceptTitleUnknown : tr.awaitAcceptTitle(name);
    final by = acceptBy == null ? '' : ' ${tr.awaitAcceptBy(when.format(acceptBy))}';
    return (title, (iAmBuyer ? tr.awaitYouPayAfter : tr.awaitTheyPayAfter) + by + shareLine, share);
  }
  final title = name == null ? tr.awaitPayTitleUnknown : tr.awaitPayTitle(name);
  final by = payBy == null ? '' : '${tr.awaitPayBy(when.format(payBy))} ';
  return (title, by + tr.awaitDontSend + shareLine, share);
}
