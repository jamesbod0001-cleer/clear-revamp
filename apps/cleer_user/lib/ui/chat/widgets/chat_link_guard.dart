import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

final _link = RegExp(r'(https?://|www\.)[^\s<>"]+', caseSensitive: false);

/// Whether a link goes to Cleer: the host is cleerpayments.com (or a subdomain of it), the same test as
/// the chat scanner (functions/shared/chat-scan.ts). "cleer-payments.com.ng" and "cleerpayments.com@evil.io" are not.
bool isCleerLink(String link) {
  final uri = Uri.tryParse(link.toLowerCase().startsWith('www.') ? 'https://$link' : link);
  if (uri == null || uri.userInfo.isNotEmpty) return false;
  final host = uri.host.toLowerCase();
  return host == 'cleerpayments.com' || host.endsWith('.cleerpayments.com');
}

/// The message with every link that doesn't go to Cleer replaced, and the hosts those links went to (to say where).
(String text, List<String> hosts) hideOutsideLinks(String body) {
  final hosts = <String>[];
  final text = body.replaceAllMapped(_link, (m) {
    final raw = m[0]!.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '');
    final trailing = m[0]!.substring(raw.length);
    if (isCleerLink(raw)) return m[0]!;
    final host = Uri.tryParse(raw.toLowerCase().startsWith('www.') ? 'https://$raw' : raw)?.host ?? '';
    if (host.isNotEmpty && !hosts.contains(host)) hosts.add(host);
    return '${tr.buyLinkHiddenInline}$trailing';
  });
  return (text, hosts);
}

// A Nigerian phone number or a 10-digit bank account number, written with or without spaces.
final _numbers = RegExp(r'(\+?234[\s-]?|0)[789][01](?:[\s-]?\d){8}\b|\b\d(?:[\s-]?\d){9}\b');

/// Scam-Off-Platform: phone numbers and account numbers in the other person's message are hidden, so nobody is paid
/// or called outside the deal. The message is kept as it was sent: Cleer can still read it if a problem is reported.
String hideNumbers(String body) => body.replaceAll(_numbers, tr.scamNumberHidden);

/// A host made to pass for Cleer's ("cleer-payments.com.ng"), as opposed to any other outside site.
bool looksLikeCleer(String host) => host.toLowerCase().contains('cleer');

/// Under a message from the other person whose link was hidden: why, where it went, and a way to check a link.
class HiddenLinkNote extends StatelessWidget {
  const HiddenLinkNote({super.key, required this.hosts});
  final List<String> hosts;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('chat-link-hidden'),
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppColors.errorLight, borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const PhosphorIcon(PhosphorIconsFill.linkBreak, size: 16, color: AppColors.error),
            const Gap(6),
            Expanded(child: Text(tr.buyLinkHidden, style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
          ]),
          const Gap(4),
          Text(tr.buyLinkWeHid, style: context.typo.bodySmall.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
          // Scam-Link's words are for a page dressed up as Cleer. Any other outside link is hidden too, and is
          // only said to go elsewhere.
          Text(hosts.any(looksLikeCleer) ? tr.buyLinkLookalikeBody : tr.buyLinkHiddenBody, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
          for (final h in hosts)
            Text(looksLikeCleer(h) ? tr.buyLinkLooksLike(h) : tr.buyLinkGoesTo(h), style: context.typo.bodySmall.copyWith(color: AppColors.grey800, fontWeight: FontWeight.w600)),
          Text(tr.buyLinkRealCleer, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 36), alignment: Alignment.centerLeft),
            onPressed: () => const VerifyLinkRoute().push(context),
            child: Text(tr.buyCheckLink),
          ),
        ]),
      );
}
