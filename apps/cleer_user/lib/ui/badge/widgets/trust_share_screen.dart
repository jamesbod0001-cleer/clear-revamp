import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Trust-Share: one place to put the seller's badge where they already sell. Every way opens the live shop page,
/// so it can't be faked with a screenshot. Stickers and the printable QR live on the badge page.
class TrustShareScreen extends HookConsumerWidget {
  const TrustShareScreen({super.key, required this.storeName, required this.storeUrl, this.trust, this.onOpenBadge});
  final String storeName, storeUrl;
  final int? trust;
  /// Opens the badge page (stickers, printable QR). Defaults to pushing it.
  final VoidCallback? onOpenBadge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done = useState<Set<String>>({});
    void mark(String k) => done.value = {...done.value, k};
    void badge() => onOpenBadge != null ? onOpenBadge!() : SellerBadgeRoute().push(context);
    Future<void> copyBio() async {
      mark('bio');
      await Clipboard.setData(ClipboardData(text: tr.sellShareBioText(storeUrl)));
    }

    Future<void> status() async {
      if (ref.read(guestModeProvider)) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sellBringGuestNoSend)));
        return;
      }
      try {
        await SharePlus.instance.share(ShareParams(text: tr.sellShareStatusText(storeName, storeUrl)));
        mark('status');
      } catch (_) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sellBringNoWhatsApp)));
      }
    }

    final rows = <(String, IconData, String, String, VoidCallback)>[
      ('sticker', PhosphorIconsDuotone.sticker, tr.sellShareStickers, tr.sellShareStickersSub, badge),
      ('bio', PhosphorIconsDuotone.instagramLogo, tr.sellShareBio, done.value.contains('bio') ? tr.bioTextCopied : tr.sellShareBioSub, copyBio),
      ('status', PhosphorIconsDuotone.whatsappLogo, tr.sellShareStatus, done.value.contains('status') ? tr.sellShareStatusDone : tr.sellShareStatusSub, status),
      ('website', PhosphorIconsDuotone.globe, tr.sellShareWebsite, tr.sellShareWebsiteSub, () => PaymentLinksRoute().push(context)),
      ('print', PhosphorIconsDuotone.printer, tr.sellSharePrint, tr.sellSharePrintSub, badge),
    ];
    return FlowPage(
      title: tr.sellShareTitle,
      listenText: tr.sellShareSub,
      children: [
        FlowHeading(tr.sellShareTitle, sub: tr.sellShareSub),
        KitCard(
          key: const Key('share-badge'),
          color: AppColors.brandTint,
          child: Row(children: [
            const KitIconBox(PhosphorIconsDuotone.shieldCheck, bg: Colors.white),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(storeName, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
                Text(trust == null ? tr.sellBringPaySafely : tr.sellBringTrustLine('$trust'), style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
              ]),
            ),
          ]),
        ),
        const Gap(12),
        for (final (key, icon, title, sub, go) in rows) ...[
          KitCard(
            key: Key('share-$key'),
            onTap: go,
            child: Row(children: [
              KitIconBox(icon),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  Text(sub, style: context.typo.bodySmall.copyWith(color: done.value.contains(key) ? AppColors.success : AppColors.grey600)),
                ]),
              ),
              PhosphorIcon(done.value.contains(key) ? PhosphorIconsFill.checkCircle : PhosphorIconsBold.caretRight, size: 16, color: done.value.contains(key) ? AppColors.success : AppColors.grey600),
            ]),
          ),
          const Gap(8),
        ],
        KitNote(text: tr.sellShareLive),
      ],
    );
  }
}
