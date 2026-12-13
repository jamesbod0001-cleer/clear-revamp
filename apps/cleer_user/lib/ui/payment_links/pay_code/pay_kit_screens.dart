import 'package:cleer/domain/providers/payment_link/pay_code_provider.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_common.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_guard_screens.dart';
import 'package:cleer/ui/payment_links/pay_code/product_photo_picker.dart';
import 'package:cleer/ui/payment_links/widgets/pay_via_cleer_guide.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Where buyers type a pay code: the public /pay page.
String get payCodePageUrl => '${AppConfig.publicHost}/pay';

/// PayBtn-1-Kit: put Pay via Cleer wherever the seller sells. Opens the checks first while the code isn't open.
class PayButtonKitScreen extends ConsumerWidget {
  const PayButtonKitScreen({super.key, required this.link});
  final PaymentLink link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(payCodeStatusProvider(link.id)).value;
    final code = status?.payCode ?? link.payCode;
    final open = status?.open ?? link.payCodeIsOpen;
    void go(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    final channels = <(Key, IconData, String, String, Widget)>[
      (const Key('kit-website'), PhosphorIconsDuotone.globe, tr.sellKitWebsite, tr.sellKitWebsiteSub, PayViaCleerGuideScreen(link: link)),
      (const Key('kit-picture'), PhosphorIconsDuotone.image, tr.sellKitPicture, tr.sellKitPictureSub, PayPictureScreen(link: link, payCode: code)),
      (const Key('kit-video'), PhosphorIconsDuotone.videoCamera, tr.sellKitVideo, tr.sellKitVideoSub, PayVideoScreen(link: link, payCode: code)),
      (const Key('kit-ads'), PhosphorIconsDuotone.megaphone, tr.sellKitAds, tr.sellKitAdsSub, PayViaCleerGuideScreen(link: link)),
      (const Key('kit-print'), PhosphorIconsDuotone.printer, tr.sellKitPrint, tr.sellKitPrintSub, PayPictureScreen(link: link, payCode: code, initialSize: PictureSize.flyer)),
    ];
    return FlowPage(
      title: tr.sellKitTitle,
      listenText: tr.sellKitIntro,
      primaryKey: const Key('kit-turn-on'),
      primaryLabel: open ? null : tr.sellKitTurnOn,
      onPrimary: open ? null : () => go(TurnOnPayCodeScreen(linkId: link.id)),
      children: [
        FlowHeading(tr.sellKitHeading, sub: tr.sellKitIntro),
        PayCodeItemCard(title: link.title, amount: link.amount),
        const Gap(12),
        if (!open) ...[
          KitBanner(key: const Key('kit-not-open'), tone: KitTone.warn, text: tr.sellKitNotOpen),
          const Gap(12),
        ],
        FlowLabel(tr.buttonPreview),
        const Center(child: PayWithCleerButton()),
        const Gap(12),
        if (code != null)
          KitCard(
            key: const Key('kit-pay-code'),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.sellKitPayCode, style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w600)),
                  const Gap(4),
                  BigCode(code, size: 26),
                  const Gap(4),
                  Text(tr.sellKitPayCodeSub(payCodePageUrl), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                ]),
              ),
              IconButton(
                tooltip: tr.copy,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code));
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sellKitCodeCopied)));
                },
                icon: const PhosphorIcon(PhosphorIconsBold.copy),
              ),
            ]),
          ),
        FlowLabel(tr.sellKitWhere),
        for (final c in channels) ...[
          KitCard(
            key: c.$1,
            onTap: () => go(c.$5),
            child: GuardCheckRow(title: c.$3, subtitle: c.$4, tone: KitTone.info, icon: c.$2, onTap: () => go(c.$5)),
          ),
          const Gap(8),
        ],
      ],
    );
  }
}

enum PictureSize { square, story, flyer, status }

double _ratio(PictureSize s) => switch (s) {
      PictureSize.square => 1,
      PictureSize.story || PictureSize.status => 9 / 16,
      PictureSize.flyer => 1 / 1.414,
    };

/// The artwork the seller saves: item, price, "Pay securely via Cleer", QR and pay code. Every element can be hidden.
class PayPictureArt extends StatelessWidget {
  const PayPictureArt({super.key, required this.link, required this.size, required this.showQr, required this.showCode, required this.showPrice, this.payCode, this.photo});
  final PaymentLink link;
  final PictureSize size;
  final bool showQr, showCode, showPrice;
  final String? payCode, photo;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: _ratio(size),
        child: Container(
          decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(16)),
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (photo != null) Expanded(flex: 3, child: StoredPhoto(photo!, height: double.infinity)) else const Spacer(flex: 2),
            const Gap(10),
            Text(link.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.2, color: AppColors.white)),
            if (showPrice && link.amount != null) Text(naira(link.amount!), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.primary)),
            const Spacer(),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                if (showQr) ...[
                  QrImageView(data: link.urlFrom(LinkChannel.picture), size: 64, padding: EdgeInsets.zero),
                  const Gap(10),
                ],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(tr.sellArtPaySecurely, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.secondary)),
                    if (showCode && payCode != null) Text(tr.sellArtScanOrType(payCode!), style: const TextStyle(fontSize: 12, color: AppColors.grey800)),
                    Text(tr.sellArtHeld, style: const TextStyle(fontSize: 11, color: AppColors.grey700)),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      );
}

/// PayBtn-3-Image: a picture or flyer with the button, QR and pay code, saved to photos.
class PayPictureScreen extends HookConsumerWidget {
  const PayPictureScreen({super.key, required this.link, this.payCode, this.initialSize = PictureSize.square});
  final PaymentLink link;
  final String? payCode;
  final PictureSize initialSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = useState(initialSize);
    final qr = useState(true);
    final code = useState(payCode != null);
    final price = useState(link.amount != null);
    final artKey = useMemoized(GlobalKey.new);
    final photos = ref.watch(payCodeStatusProvider(link.id)).value?.photos ?? link.photos;
    return FlowPage(
      title: tr.sellPictureTitle,
      primaryKey: const Key('picture-save'),
      primaryLabel: tr.sellPictureSave,
      onPrimary: () async {
        final ok = await sharePicture(context, artKey, 'pay-via-cleer.png', text: link.urlFrom(LinkChannel.picture));
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? tr.sellPictureSaved : tr.tryAgain)));
      },
      secondaryLabel: tr.sellPictureOwnPhoto,
      onSecondary: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProductPhotosScreen(link: link))),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: RepaintBoundary(
              key: artKey,
              child: PayPictureArt(link: link, size: size.value, showQr: qr.value, showCode: code.value, showPrice: price.value, payCode: payCode, photo: photos.firstOrNull),
            ),
          ),
        ),
        FlowLabel(tr.sellPictureSize),
        KitChips(children: [
          for (final (s, label) in [
            (PictureSize.square, tr.sellSizeSquare),
            (PictureSize.story, tr.sellSizeStory),
            (PictureSize.flyer, tr.sellSizeFlyer),
            (PictureSize.status, tr.sellSizeStatus),
          ])
            KitChip(key: Key('picture-size-${s.name}'), label: label, selected: size.value == s, onTap: () => size.value = s),
        ]),
        const Gap(8),
        KitSwitchRow(title: tr.sellPictureShowQr, subtitle: tr.sellPictureShowQrSub, value: qr.value, onChanged: (v) => qr.value = v),
        if (payCode != null) KitSwitchRow(title: tr.sellPictureShowCode, subtitle: tr.sellPictureShowCodeSub, value: code.value, onChanged: (v) => code.value = v),
        if (link.amount != null) KitSwitchRow(title: tr.sellPictureShowPrice, subtitle: tr.sellPictureShowPriceSub, value: price.value, onChanged: (v) => price.value = v),
        const Gap(8),
        KitNote(text: tr.sellPictureCopiedSafe),
      ],
    );
  }
}

/// PayBtn-4-Video: stickers for a video, an end card, the code to say aloud and a caption.
class PayVideoScreen extends HookWidget {
  const PayVideoScreen({super.key, required this.link, this.payCode});
  final PaymentLink link;
  final String? payCode;

  @override
  Widget build(BuildContext context) {
    final stickerKey = useMemoized(GlobalKey.new);
    final caption = tr.sellVideoCaption(link.urlFrom(LinkChannel.video));
    final say = payCode == null ? null : tr.sellVideoSay(spokenPayCode(payCode!));
    return FlowPage(
      title: tr.sellVideoTitle,
      listenText: say,
      primaryKey: const Key('video-stickers'),
      primaryLabel: tr.sellVideoDownload,
      onPrimary: () async {
        final ok = await sharePicture(context, stickerKey, 'cleer-video-sticker.png');
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? tr.sellPictureSaved : tr.tryAgain)));
      },
      secondaryLabel: tr.sellVideoCopyCaption,
      onSecondary: () {
        Clipboard.setData(ClipboardData(text: caption));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.payGuideCaptionCopied)));
      },
      children: [
        Center(
          child: RepaintBoundary(
            key: stickerKey,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.secondary, width: 2)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                QrImageView(data: link.urlFrom(LinkChannel.video), size: 72, padding: EdgeInsets.zero),
                const Gap(10),
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(tr.sellArtPaySecurely, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.secondary)),
                  if (payCode != null) Text(tr.sellVideoCodeLine(payCode!), style: const TextStyle(fontSize: 12, color: AppColors.grey800)),
                  if (link.amount != null) Text(naira(link.amount!), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                ]),
              ]),
            ),
          ),
        ),
        FlowLabel(tr.sellVideoWhatToAdd),
        KitCard(
          child: Column(children: [
            GuardCheckRow(title: tr.sellVideoCorner, subtitle: tr.sellVideoCornerSub, tone: KitTone.info, icon: PhosphorIconsBold.qrCode),
            GuardCheckRow(title: tr.sellVideoEndCard, subtitle: tr.sellVideoEndCardSub, tone: KitTone.info, icon: PhosphorIconsBold.filmSlate),
            if (say != null) GuardCheckRow(key: const Key('video-say'), title: tr.sellVideoSayIt, subtitle: say, tone: KitTone.info, icon: PhosphorIconsBold.microphone),
            GuardCheckRow(title: tr.sellVideoCaptionTitle, subtitle: caption, tone: KitTone.info, icon: PhosphorIconsBold.textAa),
          ]),
        ),
        const Gap(10),
        KitNote(text: tr.sellVideoNoButtons),
      ],
    );
  }
}

/// "Use my own photo": the seller's product photos for this code. Each gets a mark, so a copy on another seller's
/// code is caught and paused (Guard-7).
class ProductPhotosScreen extends HookConsumerWidget {
  const ProductPhotosScreen({super.key, required this.link});
  final PaymentLink link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final copied = useState(false);
    final photos = ref.watch(payCodeStatusProvider(link.id)).value?.photos ?? link.photos;

    Future<void> add() async {
      final picked = await pickProductPhotos(context, ref);
      if (picked == null || picked.isEmpty) return;
      busy.value = true;
      try {
        copied.value = await ref.read(payCodeActionsProvider).setPhotos(link.id, picked);
        if (context.mounted && !copied.value) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sellPhotosSaved)));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return FlowPage(
      title: tr.sellPhotosTitle,
      primaryKey: const Key('photos-add'),
      primaryLabel: tr.sellPhotosAdd,
      onPrimary: busy.value ? null : add,
      children: [
        FlowHeading(tr.sellPhotosHeading, sub: tr.sellPhotosSub),
        if (copied.value) ...[
          KitBanner(key: const Key('photos-copied'), tone: KitTone.bad, text: tr.sellPhotosCopied),
          const Gap(12),
        ],
        if (photos.isEmpty)
          KitNote(text: tr.sellPhotosNone)
        else
          for (final p in photos) ...[StoredPhoto(p, height: 160), const Gap(8)],
      ],
    );
  }
}
