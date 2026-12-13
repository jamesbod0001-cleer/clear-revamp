import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/badge/widgets/trust_share_screen.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:ui' as ui;

/// Seller badge kit: Instagram story card (rendered to PNG and shared), WhatsApp sticker, bio text.
/// Route: SellerBadgeRoute (/profile/badge). Uses qr_flutter and share_plus.
class SellerBadgeScreen extends HookConsumerWidget {
  SellerBadgeScreen({super.key, required this.storeName, required this.initials, required this.storeUrl, this.trust, this.completed = 0, this.lostDisputes, this.storeViews});
  /// Shown on the badge when the seller turns "Show trust score" on.
  final int? trust, lostDisputes, storeViews;
  final int completed;
  final String storeName;
  final String initials;
  final String storeUrl;
  final _storyKey = GlobalKey();
  final _stickerKey = GlobalKey();

  String get badgeUrl {
    final uri = Uri.parse(storeUrl);
    return uri.replace(queryParameters: {...uri.queryParameters, 'from': 'badge'}).toString();
  }

  String get _short => storeUrl.replaceFirst('https://', '');
  List<(String, String)> get bios => [
        (tr.badgeBioShort, tr.badgeBioShortText(_short)),
        (tr.badgeBioReassuring, tr.badgeBioReassuringText(_short)),
        if (trust != null) (tr.badgeBioWithTrust, tr.badgeBioWithTrustText(trust!, completed, _short)),
      ];
  String get bio => tr.paySafelyViaCleerEscrowYou(badgeUrl);

  Future<void> _shareBadge(
    BuildContext context, GlobalKey key, String name, double pixelRatio,
  ) async {
    final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final originBox = context.findRenderObject() as RenderBox?;
    final origin = originBox == null || !originBox.hasSize
        ? null
        : originBox.localToGlobal(Offset.zero) & originBox.size;
    try {
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null || !context.mounted) return;
        await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(data.buffer.asUint8List(), mimeType: 'image/png')],
          fileNameOverrides: [name],
          text: bio,
          sharePositionOrigin: origin,
        ));
      } finally {
        image.dispose();
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr.tryAgain)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final format = useState('story'); // story | post | sticker | bio
    final theme = useState('navy'); // navy | green | light
    final showTrust = useState(true);
    final bioPick = useState(0);
    final visits = useState<int?>(null);
    useEffect(() {
      var live = true;
      ref.read(storefrontRepositoryProvider).action('badgeAnalytics').then((r) {
        if (live) visits.value = r.fold((m) => (m['visits'] as num?)?.toInt(), (_) => null);
      }).catchError((_) {});
      return () => live = false;
    }, const []);
    // Solid colour pairs only, so the badge stays sharp when it is saved as an image.
    final t = switch (theme.value) {
      'green' => (bg: AppColors.green500, fg: AppColors.green1000, sub: AppColors.green800, pillBg: AppColors.secondary, pillFg: Colors.white, stepBg: AppColors.secondary, stepFg: AppColors.primary, border: AppColors.primary),
      'light' => (bg: Colors.white, fg: AppColors.secondary, sub: AppColors.grey600, pillBg: AppColors.secondary, pillFg: Colors.white, stepBg: AppColors.infoLight, stepFg: AppColors.secondary, border: AppColors.outline),
      _ => (bg: AppColors.secondary, fg: Colors.white, sub: AppColors.blue200, pillBg: AppColors.primary, pillFg: AppColors.green1000, stepBg: AppColors.blue800, stepFg: AppColors.primary, border: AppColors.secondary),
    };
    final square = format.value == 'post';
    final trustLine = [
      if (trust != null) tr.trust('$trust'),
      tr.badgeCompleted(completed),
      if (lostDisputes != null) tr.badgeDisputes(lostDisputes!),
    ].join(' · ');
    final steps = [tr.badgeStep1, tr.badgeStep2, tr.badgeStep3];
    void toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

    final card = RepaintBoundary(
      key: _storyKey,
      child: Container(
        width: square ? 260 : 220,
        height: square ? 260 : 392,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(22), border: Border.all(color: t.border)),
        child: Column(children: [
          Text(tr.badgeBuyWithConfidence, style: context.typo.labelSmall.copyWith(color: t.sub, letterSpacing: 1.2, fontWeight: FontWeight.w700, fontSize: 10)),
          Gap(square ? 8 : 14),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            CircleAvatar(radius: square ? 16 : 20, backgroundColor: AppColors.primaryBlueLight, child: Text(initials, style: context.typo.labelMedium.copyWith(color: AppColors.secondary, fontWeight: FontWeight.w700))),
            const Gap(8),
            Flexible(child: Text(storeName, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.titleSmall.copyWith(color: t.fg))),
          ]),
          if (showTrust.value) ...[
            const Gap(6),
            Text(trustLine, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: t.sub, fontSize: 11)),
          ],
          Gap(square ? 8 : 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: t.pillBg, borderRadius: BorderRadius.circular(20)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 14, color: t.pillFg),
              const Gap(5),
              Text(tr.paySafelyWithCleer, style: context.typo.bodySmall.copyWith(color: t.pillFg, fontWeight: FontWeight.w700)),
            ]),
          ),
          if (!square) ...[
            const Gap(12),
            for (final (i, step) in steps.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Container(
                    width: 20,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: t.stepBg, shape: BoxShape.circle),
                    child: Text('${i + 1}', style: context.typo.labelSmall.copyWith(color: t.stepFg, fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                  const Gap(8),
                  Expanded(child: Text(step, style: context.typo.bodySmall.copyWith(color: t.fg, fontSize: 11.5))),
                ]),
              ),
          ],
          const Spacer(),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(color: Colors.white, padding: const EdgeInsets.all(4), child: QrImageView(data: badgeUrl, size: square ? 46 : 58, padding: EdgeInsets.zero)),
            const Gap(10),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(tr.badgeScanOrVisit, style: context.typo.bodySmall.copyWith(color: t.sub, fontSize: 10)),
                Text(_short, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: t.fg, fontWeight: FontWeight.w700, fontSize: 11)),
              ]),
            ),
          ]),
        ]),
      ),
    );
    final sticker = RepaintBoundary(
      key: _stickerKey,
      child: Container(
        width: 168,
        height: 168,
        decoration: BoxDecoration(color: t.bg, shape: BoxShape.circle, border: Border.all(color: t.pillBg, width: 5)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(tr.badgePaidVia, style: context.typo.labelSmall.copyWith(color: t.sub, fontSize: 10, letterSpacing: 1)),
          PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 34, color: theme.value == 'navy' ? AppColors.primary : AppColors.secondary),
          Text(tr.cleer, style: context.typo.titleLarge.copyWith(color: t.fg)),
          Text(tr.badgeEscrowProtected, style: context.typo.labelSmall.copyWith(color: t.sub, fontSize: 9, letterSpacing: 1, fontWeight: FontWeight.w700)),
        ]),
      ),
    );

    final (IconData icon, String label, VoidCallback action) = switch (format.value) {
      'post' => (PhosphorIconsBold.shareNetwork, tr.badgeSharePost, () => guestGuard(context, ref, () => _shareBadge(context, _storyKey, 'cleer_post.png', 4.5))),
      'sticker' => (PhosphorIconsFill.whatsappLogo, tr.saveSticker, () => guestGuard(context, ref, () => _shareBadge(context, _stickerKey, 'cleer_sticker.png', 4))),
      'bio' => (PhosphorIconsBold.copy, tr.badgeCopyBio, () async {
          await Clipboard.setData(ClipboardData(text: bios[bioPick.value.clamp(0, bios.length - 1)].$2));
          toast(tr.bioTextCopied);
        }),
      _ => (PhosphorIconsFill.instagramLogo, tr.shareToInstagramStory, () => guestGuard(context, ref, () => _shareBadge(context, _storyKey, 'cleer_story.png', 5.4))),
    };

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.sellerBadge, style: context.typo.titleLarge),
          Text(tr.badgeSubtitle, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        ]),
        backgroundColor: AppColors.surfaceMuted,
        actions: [
          // Trust-Share: every way to put the badge where the seller already sells.
          IconButton(
            key: const Key('badge-share'),
            tooltip: tr.sellShareOpen,
            icon: const PhosphorIcon(PhosphorIconsBold.shareNetwork),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (inner) => TrustShareScreen(storeName: storeName, storeUrl: storeUrl, trust: trust, onOpenBadge: () => Navigator.of(inner).pop()),
            )),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            KitSegments<String>(
              items: [('story', tr.badgeStory, null), ('post', tr.badgePost, null), ('sticker', tr.badgeSticker, null), ('bio', tr.badgeBio, null)],
              value: format.value,
              onChanged: (v) => format.value = v,
            ),
            const Gap(14),
            if (format.value == 'bio')
              for (final (i, b) in bios.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: KitCard(
                    borderColor: bioPick.value == i ? AppColors.brandDeep : null,
                    padding: const EdgeInsets.all(12),
                    onTap: () => bioPick.value = i,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      PhosphorIcon(bioPick.value == i ? PhosphorIconsFill.radioButton : PhosphorIconsRegular.circle, size: 20, color: bioPick.value == i ? AppColors.brandDeep : AppColors.grey300),
                      const Gap(10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(b.$1, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
                          Text(b.$2, style: context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.4)),
                        ]),
                      ),
                    ]),
                  ),
                )
            else
              Center(child: format.value == 'sticker' ? sticker : card),
            if (format.value != 'bio') ...[
              const Gap(14),
              KitCard(
                child: Column(children: [
                  Row(children: [
                    Expanded(child: Text(tr.badgeColour, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600))),
                    for (final (k, colour, name) in [('navy', AppColors.secondary, tr.badgeNavy), ('green', AppColors.green500, tr.badgeGreen), ('light', Colors.white, tr.badgeLight)])
                      Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Semantics(
                          button: true,
                          selected: theme.value == k,
                          label: name,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => theme.value = k,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(color: colour, shape: BoxShape.circle, border: Border.all(color: theme.value == k ? AppColors.brandDeep : AppColors.outline, width: theme.value == k ? 3 : 1)),
                              child: theme.value == k ? Center(child: PhosphorIcon(PhosphorIconsBold.check, size: 14, color: k == 'navy' ? Colors.white : AppColors.secondary)) : null,
                            ),
                          ),
                        ),
                      ),
                  ]),
                  if (format.value != 'sticker') ...[
                    const Divider(height: 20, color: AppColors.surfaceSoft),
                    KitSwitchRow(title: tr.badgeShowTrust, subtitle: trustLine, value: showTrust.value, onChanged: (v) => showTrust.value = v),
                  ],
                ]),
              ),
            ],
            const Gap(14),
            KitPrimaryButton(label: label, icon: icon, navy: true, onPressed: action),
            if (format.value == 'post') ...[
              const Gap(6),
              Text(tr.badgeSharePostSub, key: const Key('badge-post-sub'), textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            ],
            const Gap(8),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: badgeUrl));
                toast(tr.linkCopied);
              },
              icon: PhosphorIcon(PhosphorIconsBold.link, size: 16),
              label: Text(tr.badgeCopyStoreLink),
            ),
            const Gap(18),
            KitStats(items: [
              (visits.value == null ? '—' : '${visits.value}', tr.badgeVisits),
              (storeViews == null ? '—' : '$storeViews', tr.storeViews),
              ('$completed', tr.badgeCompletedDeals),
            ]),
            const Gap(6),
            Text(tr.badgeStatsNote, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, fontSize: 11)),
            const Gap(6),
            Text(tr.badgeLiveNote, key: const Key('badge-live-note'), textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, fontSize: 11)),
          ]),
        ),
      ),
    );
  }
}
