import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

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
    this.locked = true,
  });

  final Agreement agreement;
  final String lockedToMasked;
  final List<(String label, String when)> events; // from linkEventsByAgreement
  final Future<void> Function() onRevoke;
  final Future<void> Function() onRegenerate;
  final bool isRevoked;
  /// A phone number was set for this link.
  final bool locked;

  /// Title, detail and value of the phone row. Only a seller's request is held to the invited number; a buyer's
  /// offer can be accepted by whoever opens it, with a bank account in their own name, so that row claims no lock
  /// and shows no "On".
  static (String, String, String) phoneRow({required bool locked, required bool buyerCreated, required String masked}) => !locked
      ? (tr.lockedToTheirNumber, tr.linkNoNumberSet, tr.offLabel)
      : buyerCreated
          ? (tr.linkMadeForTheirNumber, tr.linkInvitedMustUseOwnBank(masked), '')
          : (tr.lockedToTheirNumber, tr.onlyCanAccept(masked), tr.one0049);

  static Future<void> show(BuildContext context, LinkSecuritySheet sheet) => CustomBottomSheet.show(context: context, child: sheet);

  @override
  Widget build(BuildContext context) {
    Widget row(PhosphorIconData i, String t, String d, String v) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(backgroundColor: context.color.successLight, child: PhosphorIcon(i, color: context.color.success, size: 18)),
          title: Text(t, style: context.typo.titleSmall),
          subtitle: Text(d, style: context.typo.bodySmall),
          trailing: v.isEmpty ? null : Text(v, style: context.typo.bodySmall.copyWith(color: context.color.success, fontWeight: FontWeight.w600)),
        );
    final buyerCreated = agreement.initiatorRole == InitiatorRole.sender;
    final phone = phoneRow(locked: locked, buyerCreated: buyerCreated, masked: lockedToMasked);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.linkSecurity, style: context.typo.headlineSmall),
      const Gap(4),
      if (buyerCreated || locked)
        Text(buyerCreated ? tr.linkSecurityBuyerIntro : tr.onlyTheRightPersonCanOpen, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
      const Gap(12),
      row(!locked ? PhosphorIconsRegular.lockKeyOpen : buyerCreated ? PhosphorIconsRegular.phone : PhosphorIconsFill.lockKey, phone.$1, phone.$2, phone.$3),
      row(PhosphorIconsRegular.numberCircleOne, tr.singleUse, tr.stopsWorkingOnceAccepted, tr.one0049),
      row(PhosphorIconsRegular.eyeSlash, tr.detailsHiddenUntilVerified, tr.previewShowsFirstNameAmountRange, tr.always),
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
        icon: PhosphorIcon(PhosphorIconsBold.linkBreak),
        label: Text(isRevoked ? tr.createANewLink : tr.revokeThisLink),
      ),
      const Gap(16),
    ]);
  }
}
