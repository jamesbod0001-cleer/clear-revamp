import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:io';
import 'dart:ui' as ui;

/// Seller badge kit: Instagram story card (rendered to PNG and shared), WhatsApp sticker, bio text.
/// Route: SellerBadgeRoute (/profile/badge). pubspec: path_provider, qr_flutter, share_plus.
class SellerBadgeScreen extends ConsumerWidget {
  SellerBadgeScreen({super.key, required this.storeName, required this.initials, required this.storeUrl});
  final String storeName;
  final String initials;
  final String storeUrl;
  final _storyKey = GlobalKey();
  final _stickerKey = GlobalKey();

  String get bio => tr.paySafelyViaCleerEscrowYou('${storeUrl}');

  Future<void> _shareStory() async {
    final boundary = _storyKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 5.4); // 200×356 → 1080×1920
    final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final file = File('${(await getTemporaryDirectory()).path}/cleer_story.png')..writeAsBytesSync(bytes);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: bio));
  }

  Future<void> _shareSticker() async {
    final boundary = _stickerKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 512 / 128); // 128 → 512px square, transparent background
    final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final file = File('${(await getTemporaryDirectory()).path}/cleer_sticker.png')..writeAsBytesSync(bytes);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: tr.payMeSafelyWithCleer('${storeUrl}')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.sellerBadge), backgroundColor: AppColors.surfaceMuted),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Center(
          child: RepaintBoundary(
            key: _storyKey,
            child: Container(
              width: 200,
              height: 356,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(22)),
              child: Column(children: [
                const Gap(20),
                CircleAvatar(radius: 32, backgroundColor: context.color.primaryBlueLight, child: Text(initials, style: context.typo.titleLarge.copyWith(color: context.color.secondary))),
                const Gap(10),
                Text(storeName, textAlign: TextAlign.center, style: context.typo.titleMedium.copyWith(color: Colors.white)),
                const Gap(10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(color: context.color.primary, borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    PhosphorIcon(PhosphorIcons.shieldCheck(PhosphorIconsStyle.fill), size: 14, color: context.color.green1000),
                    const Gap(5),
                    Text(tr.paySafelyWithCleer, style: context.typo.bodySmall.copyWith(color: context.color.green1000, fontWeight: FontWeight.w600)),
                  ]),
                ),
                const Gap(10),
                Text(tr.yourMoneyStaysInEscrowUntil, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: context.color.blue200)),
                const Spacer(),
                Container(color: Colors.white, padding: const EdgeInsets.all(6), child: QrImageView(data: storeUrl, size: 64)),
                const Gap(6),
                Text(storeUrl.replaceFirst('https://', ''), style: context.typo.bodySmall.copyWith(color: context.color.primaryBlueLight)),
              ]),
            ),
          ),
        ),
        // Off-screen 128×128 sticker artwork (rendered to a 512×512 PNG on share).
        Offstage(child: RepaintBoundary(key: _stickerKey, child: SizedBox(width: 128, height: 128, child: Container(
          decoration: BoxDecoration(color: context.color.primary, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            PhosphorIcon(PhosphorIcons.shieldCheck(PhosphorIconsStyle.fill), size: 36, color: context.color.green1000),
            Text(tr.paySafelyWithCleer78647, textAlign: TextAlign.center, style: context.typo.labelMedium.copyWith(color: context.color.green1000, fontWeight: FontWeight.w700)),
          ]),
        )))),
        const Gap(20),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: context.color.secondary, foregroundColor: Colors.white),
          onPressed: () => guestGuard(context, ref, _shareStory),
          icon: PhosphorIcon(PhosphorIcons.instagramLogo(PhosphorIconsStyle.fill)),
          label: Text(tr.shareToInstagramStory),
        ),
        const Gap(8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => guestGuard(context, ref, _shareSticker),
              icon: PhosphorIcon(PhosphorIcons.whatsappLogo(PhosphorIconsStyle.fill)),
              label: Text(tr.saveSticker),
            ),
          ),
          const Gap(8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: bio));
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.bioTextCopied)));
              },
              icon: PhosphorIcon(PhosphorIcons.copy(PhosphorIconsStyle.bold)),
              label: Text(tr.copyBio),
            ),
          ),
        ]),
      ]),
    );
  }
}
