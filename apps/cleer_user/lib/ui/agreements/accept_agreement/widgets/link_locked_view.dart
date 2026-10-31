import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Shown by AcceptAgreementScreen when joinAgreement/getAgreementPreview throws
/// LINK_LOCKED_TO_OTHER_NUMBER, LINK_EXPIRED, LINK_ALREADY_USED or LINK_UNAVAILABLE.
enum LinkBlockReason { otherNumber, expired, used, unavailable }

LinkBlockReason? linkBlockReasonFrom(Object error) {
  final m = error.toString();
  if (m.contains('LINK_LOCKED_TO_OTHER_NUMBER')) return LinkBlockReason.otherNumber;
  if (m.contains('LINK_EXPIRED')) return LinkBlockReason.expired;
  if (m.contains('LINK_ALREADY_USED')) return LinkBlockReason.used;
  if (m.contains('LINK_UNAVAILABLE') || m.contains('no longer available')) return LinkBlockReason.unavailable;
  return null;
}

class LinkLockedView extends StatelessWidget {
  const LinkLockedView({super.key, required this.reason, this.lockedToMasked, this.onReport});
  final LinkBlockReason reason;
  final String? lockedToMasked;
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final (title, body, scam) = switch (reason) {
      LinkBlockReason.otherNumber => (
          'This agreement is for someone else',
          'It’s locked to ${lockedToMasked ?? 'a different number'}, so you can’t view or accept it. If someone forwarded it asking for payment, it may be a scam.',
          true
        ),
      LinkBlockReason.expired => ('This link has expired', 'Ask the sender to share a new link from inside the Cleer app.', false),
      LinkBlockReason.used => ('This link has already been used', 'Someone already accepted this agreement. Links work once.', true),
      LinkBlockReason.unavailable => ('This link isn’t available', 'It may have been cancelled, revoked or typed incorrectly.', false),
    };
    return Padding(
      padding: Dimens.of(context).edgeInsetsScreenSymmetric,
      child: Column(children: [
        const Spacer(),
        StatusCircleIcon(type: scam ? .error : .warning),
        const Gap(24),
        Text(title, textAlign: TextAlign.center, style: context.typo.headlineSmall),
        const Gap(8),
        Text(body, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
        const Spacer(),
        if (scam && onReport != null)
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: context.color.error, foregroundColor: Colors.white),
            onPressed: onReport,
            icon: PhosphorIcon(PhosphorIcons.flag(PhosphorIconsStyle.bold)),
            label: const Text('Report this link'),
          ),
        TextButton(onPressed: () => VerifyLinkRoute().push(context), child: const Text('Verify a different link')),
      ]),
    );
  }
}
