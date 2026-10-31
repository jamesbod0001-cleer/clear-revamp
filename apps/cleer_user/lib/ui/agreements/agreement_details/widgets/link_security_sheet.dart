import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Initiator-only controls for a pending agreement link: lock, single-use, expiry,
/// activity log and revoke / regenerate. Wire callbacks to the new mutations.
class LinkSecuritySheet extends StatelessWidget {
  const LinkSecuritySheet({
    super.key,
    required this.agreement,
    required this.lockedToMasked,
    required this.events,
    required this.onRevoke,
    required this.onRegenerate,
    this.isRevoked = false,
  });

  final Agreement agreement;
  final String lockedToMasked;
  final List<(String label, String when)> events; // from linkEventsByAgreement
  final Future<void> Function() onRevoke;
  final Future<void> Function() onRegenerate;
  final bool isRevoked;

  static Future<void> show(BuildContext context, LinkSecuritySheet sheet) => CustomBottomSheet.show(context: context, child: sheet);

  @override
  Widget build(BuildContext context) {
    Widget row(PhosphorIconData i, String t, String d, String v) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(backgroundColor: context.color.successLight, child: PhosphorIcon(i, color: context.color.success, size: 18)),
          title: Text(t, style: context.typo.titleSmall),
          subtitle: Text(d, style: context.typo.bodySmall),
          trailing: Text(v, style: context.typo.bodySmall.copyWith(color: context.color.success, fontWeight: FontWeight.w600)),
        );
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.linkSecurity, style: context.typo.headlineSmall),
      const Gap(4),
      Text(tr.onlyTheRightPersonCanOpen, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
      const Gap(12),
      row(PhosphorIcons.lockKey(PhosphorIconsStyle.fill), tr.lockedToTheirNumber, tr.onlyCanAccept('${lockedToMasked}'), tr.one0049),
      row(PhosphorIcons.numberCircleOne(), tr.singleUse, tr.stopsWorkingOnceAccepted, tr.one0049),
      row(PhosphorIcons.eyeSlash(), tr.detailsHiddenUntilVerified, tr.previewShowsFirstNameAmountRange, tr.always),
      const Gap(8),
      Text(tr.linkActivity, style: context.typo.bodySmall.copyWith(color: context.color.grey500, letterSpacing: 1)),
      const Gap(6),
      for (final e in events)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [Expanded(child: Text(e.$1, style: context.typo.bodySmall)), Text(e.$2, style: context.typo.bodySmall.copyWith(color: context.color.grey500))]),
        ),
      const Gap(16),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: context.color.error, side: BorderSide(color: context.color.errorLight)),
        onPressed: isRevoked ? onRegenerate : onRevoke,
        icon: PhosphorIcon(PhosphorIcons.linkBreak(PhosphorIconsStyle.bold)),
        label: Text(isRevoked ? tr.createANewLink : tr.revokeThisLink),
      ),
      const Gap(16),
    ]);
  }
}
