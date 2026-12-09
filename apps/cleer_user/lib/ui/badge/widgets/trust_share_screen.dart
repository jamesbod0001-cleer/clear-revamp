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
import 'package:cleer/ui/payment_links/widgets/pay_via_cleer_guide.dart' show payButtonEmbed;
import 'package:cleer/ui/trust/trust_band_ui.dart';
import 'package:cleer_core/config/trust_bands.dart';
import 'package:flutter/rendering.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'dart:ui' as ui;

/// Trust-Share: one place to put the seller's badge where they already sell. Every way opens the live shop page,
/// so it can't be faked with a screenshot. Board: Trust-Share (two sticker previews, four ways, the live note).
/// Tapping a sticker or "Print stickers" opens the badge page, where they're saved in colour and size.
class TrustShareScreen extends HookConsumerWidget {
  const TrustShareScreen({super.key, required this.storeName, required this.storeUrl, this.trust, this.onOpenBadge});
  final String storeName, storeUrl;
  final int? trust;
  /// Opens the badge page (stickers, printable QR). Defaults to pushing it.
  final VoidCallback? onOpenBadge;

  static String initialsOf(String name) {
    final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return words.take(2).map((w) => w.characters.first.toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done = useState<Set<String>>({});
    final storyKey = useMemoized(GlobalKey.new);
    void mark(String k) => done.value = {...done.value, k};
    void toast(String m) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
    void badge() => onOpenBadge != null ? onOpenBadge!() : SellerBadgeRoute().push(context);
    String from(String where) {
      final u = Uri.parse(storeUrl);
      return u.replace(queryParameters: {...u.queryParameters, 'from': where}).toString();
    }

    Future<void> copyBio() async {
      await Clipboard.setData(ClipboardData(text: tr.sellShareBioText(from('bio'))));
      mark('bio');
    }

    Future<void> copyEmbed() async {
      await Clipboard.setData(ClipboardData(text: payButtonEmbed(from('website'))));
      toast(tr.embedCodeCopied);
    }

    // Goes out as a picture (the story sticker) with the link, so the status shows the badge, not just text.
    Future<void> status() async {
      if (ref.read(guestModeProvider)) {
        toast(tr.sellBringGuestNoSend);
        return;
      }
      final text = tr.sellShareStatusText(storeName, from('status'));
      try {
        final boundary = storyKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
        final image = boundary == null ? null : await boundary.toImage(pixelRatio: 4);
        final data = image == null ? null : await image.toByteData(format: ui.ImageByteFormat.png);
        image?.dispose();
        await SharePlus.instance.share(ShareParams(
          text: text,
          files: data == null ? null : [XFile.fromData(data.buffer.asUint8List(), mimeType: 'image/png')],
          fileNameOverrides: data == null ? null : ['cleer_badge.png'],
        ));
        mark('status');
      } catch (_) {
        if (context.mounted) toast(tr.sellBringNoWhatsApp);
      }
    }

    final look = trust == null ? null : trustBandLook(TrustBands.of(trust));
    Widget tile(Key key, Widget art, String label) => SizedBox(
          width: 168,
          child: Material(
            key: key,
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: badge,
              child: Column(children: [
                art,
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(label, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey800)),
                ),
              ]),
            ),
          ),
        );
    final story = RepaintBoundary(
      key: storyKey,
      child: Container(
        width: 168,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [AppColors.splashTop, AppColors.splashBottom])),
        child: Column(children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.primaryBlueLight, borderRadius: BorderRadius.circular(10)),
            child: Text(initialsOf(storeName), style: context.typo.labelMedium.copyWith(color: AppColors.secondary, fontWeight: FontWeight.w700)),
          ),
          const Gap(6),
          Text(storeName, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.labelLarge.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
          if (look != null) ...[
            const Gap(6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
              child: Text(tr.xtraTrustPill('$trust', look.label), style: context.typo.labelSmall.copyWith(color: look.color, fontWeight: FontWeight.w700, fontSize: 11)),
            ),
          ],
          const Gap(6),
          Text(tr.sellSharePayMe, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: Colors.white.withValues(alpha: .8), fontSize: 11)),
        ]),
      ),
    );
    final shop = Container(
      width: 168,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.outline), borderRadius: const BorderRadius.vertical(top: Radius.circular(16))),
      child: Column(children: [
        QrImageView(data: from('sticker'), size: 72, padding: EdgeInsets.zero),
        const Gap(8),
        Text(tr.badgeScanOrVisit, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
      ]),
    );

    final rows = <(String, IconData, String, String, Future<void> Function())>[
      ('bio', PhosphorIconsDuotone.instagramLogo, done.value.contains('bio') ? tr.bioTextCopied : tr.sellShareBio, tr.sellShareBioSub, copyBio),
      ('status', PhosphorIconsDuotone.whatsappLogo, done.value.contains('status') ? tr.sellShareStatusDone : tr.sellShareStatus, tr.sellShareStatusSub, status),
      ('website', PhosphorIconsDuotone.globe, tr.sellShareWebsite, tr.sellShareWebsiteSub, copyEmbed),
      ('print', PhosphorIconsDuotone.printer, tr.sellSharePrint, tr.sellSharePrintSub, () async => badge()),
    ];
    return FlowPage(
      title: tr.sellShareTitle,
      listenText: tr.sellShareSub,
      children: [
        Text(tr.sellShareSub, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800, fontWeight: FontWeight.w500, height: 1.5)),
        const Gap(12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            tile(const Key('share-story'), story, tr.badgeStory),
            const Gap(10),
            tile(const Key('share-shop'), shop, tr.sellShareShopSticker),
          ]),
        ),
        const Gap(12),
        Container(
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.outline), borderRadius: BorderRadius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.white,
            child: Column(children: [
              for (final (i, (key, icon, title, sub, go)) in rows.indexed) ...[
                if (i > 0) const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                InkWell(
                  key: Key('share-$key'),
                  onTap: go,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      KitIconBox(icon, size: 40),
                      const Gap(12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(title, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: done.value.contains(key) ? AppColors.success : AppColors.grey1000)),
                          const Gap(1),
                          Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                        ]),
                      ),
                      PhosphorIcon(done.value.contains(key) ? PhosphorIconsFill.checkCircle : PhosphorIconsBold.caretRight, size: 16, color: done.value.contains(key) ? AppColors.success : AppColors.grey1000),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        ),
        const Gap(12),
        KitNote(text: tr.sellShareLive),
      ],
    );
  }
}
