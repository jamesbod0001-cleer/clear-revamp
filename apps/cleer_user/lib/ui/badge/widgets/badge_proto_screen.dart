// Seller badge kit, laid out one for one from the prototype's Seller badge screen.
// Defaults to the prototype's sample shop; pass a real shop's name, initials and link to show those instead.
import 'package:cleer/ui/business/tools/proto_kit.dart' show pt, w6, say;
import 'package:cleer/ui/common/proto_page.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';

class _Theme {
  const _Theme(this.bg, this.fg, this.sub, this.accent, this.ring, this.glow, this.pillBg, this.pillFg, this.stepBg, this.stepFg, this.footBg);
  final Color bg, fg, sub, accent, ring, glow, pillBg, pillFg, stepBg, stepFg, footBg;
}

const _themes = {
  'navy': _Theme(AppColors.secondary, AppColors.background, AppColors.blue300, AppColors.primary, AppColors.primaryA45, AppColors.primaryBlueA28, AppColors.primary, AppColors.green1000, AppColors.primaryA16, AppColors.green400, AppColors.backgroundA08),
  'green': _Theme(AppColors.green500, AppColors.green1000, AppColors.green900, AppColors.secondary, AppColors.secondaryA35, AppColors.backgroundA45, AppColors.secondary, AppColors.background, AppColors.secondary, AppColors.primary, AppColors.secondaryA08),
  'light': _Theme(AppColors.white, AppColors.secondary, AppColors.grey600, AppColors.green700, AppColors.primaryBlueLight, AppColors.primaryBlueA18, AppColors.secondary, AppColors.background, AppColors.infoLight, AppColors.secondary, AppColors.surfaceMuted),
};

class BadgeProtoScreen extends HookWidget {
  const BadgeProtoScreen({super.key, this.storeName = 'Tunde’s Gadgets', this.initials = 'TB', this.link = 'cleerpayments.com/tunde', this.trust = 92, this.completed = 34, this.stats = const ['1,284', '96', '14']});
  final String storeName, initials, link;
  final int trust, completed;
  final List<String> stats;

  @override
  Widget build(BuildContext context) {
    final fmt = useState('story');
    final themeKey = useState('navy');
    final showTrust = useState(true);
    final bio = useState(0);
    final t = _themes[themeKey.value]!;
    final artKey = useMemoized(GlobalKey.new);
    // Turns the badge on screen into a PNG and hands it to the share sheet (a download on the web).
    Future<void> shareArt(String fallback) async {
      final boundary = artKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      try {
        final image = await boundary.toImage(pixelRatio: 3);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (data == null || !context.mounted) return;
        await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(data.buffer.asUint8List(), mimeType: 'image/png')],
          fileNameOverrides: ['cleer-badge-${fmt.value}.png'],
          text: 'Pay safely with Cleer · $link',
        ));
      } catch (_) {
        if (context.mounted) say(context, fallback);
      }
    }

    final bios = [
      ('Short', '🔒 Pay safely with Cleer · $link'),
      ('Reassuring', 'Pay via Cleer — your money is held safely until you receive your order. No delivery, no payment. $link'),
      ('With trust', '✅ Verified seller · Trust $trust · $completed safe deliveries. Pay with Cleer: $link'),
    ];
    final primary = {
      'story': (PhosphorIconsFill.instagramLogo, 'Share to Instagram story', 'Story image ready · opening Instagram'),
      'sticker': (PhosphorIconsFill.whatsappLogo, 'Add to WhatsApp stickers', 'Sticker added to WhatsApp'),
      'post': (PhosphorIconsBold.shareNetwork, 'Share post', 'Post image ready · choose an app'),
      'bio': (PhosphorIconsBold.copy, 'Copy bio text', 'Bio text copied'),
    }[fmt.value]!;

    Widget glow(double size) => Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [t.glow, t.glow.withValues(alpha: 0)])));
    Widget pill() => Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(color: t.pillBg, borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 11, color: t.pillFg),
            const SizedBox(width: 5),
            Text(tr.paySafelyWithCleer, style: pt(11, w: w6, c: t.pillFg)),
          ]),
        );
    const shadow = [BoxShadow(color: AppColors.secondaryA55, blurRadius: 34, spreadRadius: -18, offset: Offset(0, 16))];

    Widget story() => Container(
          width: 220,
          height: 392,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(20), boxShadow: shadow),
          child: Stack(children: [
            Positioned(right: -50, top: -50, child: glow(170)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
              child: Column(children: [
                Text(tr.badgeBuyWithConfidence, style: pt(9, w: w6, c: t.sub, ls: .14)),
                const SizedBox(height: 10),
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: AppColors.primaryBlueLight, shape: BoxShape.circle, boxShadow: [BoxShadow(color: t.ring, spreadRadius: 3)]),
                  child: Text(initials, style: pt(19, w: w6, c: PP.navy)),
                ),
                const SizedBox(height: 8),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Flexible(child: Text(storeName, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(17, w: w6, c: t.fg, h: 1.15))),
                  const SizedBox(width: 5),
                  PhosphorIcon(PhosphorIconsFill.sealCheck, size: 15, color: t.accent),
                ]),
                if (showTrust.value) ...[const SizedBox(height: 8), Text(tr.trustCompleted0Disputes('$trust', '$completed'), style: pt(11, c: t.sub))],
                const SizedBox(height: 8),
                pill(),
                const SizedBox(height: 10),
                for (final (i, s) in ['You pay through Cleer', 'I ship your order', 'You check it, then release'].indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(children: [
                      Container(width: 18, height: 18, alignment: Alignment.center, decoration: BoxDecoration(color: t.stepBg, shape: BoxShape.circle), child: Text('${i + 1}', style: pt(10, w: w6, c: t.stepFg, h: 1))),
                      const SizedBox(width: 8),
                      Expanded(child: Text(s, style: pt(11, c: t.fg))),
                    ]),
                  ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(color: t.footBg, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Container(width: 54, height: 54, padding: const EdgeInsets.all(5), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)), child: const CustomPaint(painter: _QrPainter())),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr.badgeScanOrVisit, style: pt(10, c: t.sub)),
                        const SizedBox(height: 1),
                        Text(link, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(12, w: w6, c: t.fg)),
                      ]),
                    ),
                  ]),
                ),
              ]),
            ),
          ]),
        );

    Widget sticker() => Container(
          width: 190,
          height: 190,
          padding: const EdgeInsets.all(7),
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: AppColors.blackA35, blurRadius: 24, spreadRadius: -10, offset: Offset(0, 10))]),
          child: Container(
            decoration: BoxDecoration(color: t.bg, shape: BoxShape.circle, border: Border.all(color: t.ring, width: 2)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 40, color: t.accent),
              const SizedBox(height: 4),
              Text(tr.paidViaCleer, textAlign: TextAlign.center, style: pt(17, w: w6, c: t.fg, h: 1.05)),
              const SizedBox(height: 4),
              Text(tr.rtHeldSafelyBadge, style: pt(10, w: w6, c: t.sub, ls: .08)),
            ]),
          ),
        );

    Widget post() => Container(
          width: 270,
          height: 270,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(18), boxShadow: shadow),
          child: Stack(children: [
            Positioned(right: -50, bottom: -60, child: glow(200)),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(width: 34, height: 34, alignment: Alignment.center, decoration: const BoxDecoration(color: AppColors.primaryBlueLight, shape: BoxShape.circle), child: Text(initials, style: pt(13, w: w6, c: PP.navy))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Flexible(child: Text(storeName, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(13, w: w6, c: t.fg))),
                        const SizedBox(width: 4),
                        PhosphorIcon(PhosphorIconsFill.sealCheck, size: 13, color: t.accent),
                      ]),
                      if (showTrust.value) Text(tr.trustedBy('$trust', '$completed'), style: pt(10, c: t.sub)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 16),
                Text(tr.yourMoneyIsSafeUntilYour, style: pt(24, w: w6, c: t.fg, h: 1.1, ls: -.02)),
                const SizedBox(height: 10),
                Text(tr.payThroughCleerIOnlyGet, style: pt(11, c: t.sub, h: 1.4)),
                const Spacer(),
                Row(children: [pill(), const Spacer(), Flexible(child: Text(link, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(11, w: w6, c: t.fg)))]),
              ]),
            ),
          ]),
        );

    Widget bioList() => Column(children: [
          for (final (i, b) in bios.indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
              child: ProtoCard(
                radius: 14,
                border: bio.value == i ? PP.brand : PP.line,
                borderWidth: 2,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () => bio.value = i,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 1), child: PhosphorIcon(bio.value == i ? PhosphorIconsFill.radioButton : PhosphorIconsRegular.circle, size: 18, color: bio.value == i ? PP.brand : PP.grey2)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(b.$1.toUpperCase(), style: pt(11, w: w6, c: PP.grey, ls: .04)),
                      const SizedBox(height: 3),
                      Text(b.$2, style: pt(13, c: PP.ink, h: 1.45)),
                    ]),
                  ),
                ]),
              ),
            ),
        ]);

    return ProtoPage(
      title: 'Seller badge',
      subtitle: 'Show buyers your money-back promise',
      gap: 16,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: AppColors.cFFE9EBEF, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            for (final (k, label, icon) in [('story', 'Story', PhosphorIconsBold.deviceMobile), ('post', 'Post', PhosphorIconsBold.square), ('sticker', 'Sticker', PhosphorIconsBold.sticker), ('bio', 'Bio', PhosphorIconsBold.textAa)])
              Expanded(
                child: GestureDetector(
                  onTap: () => fmt.value = k,
                  child: Container(
                    height: 34,
                    decoration: BoxDecoration(
                      color: fmt.value == k ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: fmt.value == k ? const [BoxShadow(color: AppColors.blackA08, blurRadius: 2, offset: Offset(0, 1))] : null,
                    ),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      PhosphorIcon(icon, size: 12, color: fmt.value == k ? PP.brand : PP.grey),
                      const SizedBox(width: 5),
                      Text(label, style: pt(12, w: w6, c: fmt.value == k ? PP.brand : PP.grey)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
        Container(
          constraints: BoxConstraints(minHeight: fmt.value == 'bio' ? 0 : (fmt.value == 'story' ? 428 : 300)),
          padding: const EdgeInsets.all(18),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AppColors.cFFE9EBEF, borderRadius: BorderRadius.circular(22)),
          child: fmt.value == 'bio' ? bioList() : RepaintBoundary(key: artKey, child: switch (fmt.value) { 'post' => post(), 'sticker' => sticker(), _ => story() }),
        ),
        if (fmt.value != 'bio')
          ProtoCard(
            radius: 16,
            padding: EdgeInsets.zero,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  Expanded(child: Text(tr.badgeColour, style: pt(14, w: w6, c: PP.ink))),
                  for (final k in _themes.keys)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: GestureDetector(
                        onTap: () => themeKey.value = k,
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: _themes[k]!.bg,
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: themeKey.value == k ? PP.brand : AppColors.outline, spreadRadius: themeKey.value == k ? 4 : 3), const BoxShadow(color: Colors.white, spreadRadius: 2)],
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 4),
                ]),
              ),
              InkWell(
                onTap: () => showTrust.value = !showTrust.value,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: PP.hair))),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr.badgeShowTrust, style: pt(14, w: w6, c: PP.ink)),
                        const SizedBox(height: 1),
                        Text(tr.trustCompletedTransactions('$trust', '$completed'), style: pt(12, c: PP.grey)),
                      ]),
                    ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 44,
                      height: 26,
                      padding: const EdgeInsets.all(3),
                      alignment: showTrust.value ? Alignment.centerRight : Alignment.centerLeft,
                      decoration: BoxDecoration(color: showTrust.value ? PP.green : AppColors.grey200, borderRadius: BorderRadius.circular(13)),
                      child: Container(width: 20, height: 20, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: AppColors.blackA20, blurRadius: 2, offset: Offset(0, 1))])),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        Column(children: [
          ProtoButton(primary.$2, icon: primary.$1, bg: PP.mint, fg: PP.navy, onTap: () async {
            if (fmt.value == 'bio') {
              await Clipboard.setData(ClipboardData(text: bios[bio.value].$2));
              if (context.mounted) say(context, primary.$3);
            } else {
              await shareArt(primary.$3);
            }
          }),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: ProtoButton('Save image', icon: PhosphorIconsBold.downloadSimple, bg: Colors.white, fg: PP.navy, border: PP.line, height: 44, radius: 12, size: 14, onTap: () => fmt.value == 'bio' ? say(context, 'Choose Story, Post or Sticker to save an image') : shareArt('Saved to Photos'))),
            const SizedBox(width: 8),
            Expanded(
              child: ProtoButton('Copy store link', icon: PhosphorIconsBold.linkSimple, bg: Colors.white, fg: PP.navy, border: PP.line, height: 44, radius: 12, size: 14, onTap: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (context.mounted) say(context, '$link copied');
              }),
            ),
          ]),
        ]),
        ProtoCard(
          radius: 16,
          padding: EdgeInsets.zero,
          child: IntrinsicHeight(
            child: Row(children: [
              for (final (i, k) in ['Badge views', 'Store visits', 'Paid orders'].indexed) ...[
                if (i > 0) const VerticalDivider(width: 1, color: PP.hair),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(stats[i], style: pt(18, w: w6, c: PP.navy)),
                      const SizedBox(height: 2),
                      Text(k, style: pt(11, c: PP.grey)),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        ),
        Text(tr.badgeStatsFromTheLast30, textAlign: TextAlign.center, style: pt(12, c: PP.grey2)),
      ],
    );
  }
}

/// The prototype's stand-in QR pattern: a fixed 6 by 6 grid.
class _QrPainter extends CustomPainter {
  const _QrPainter();
  static const _rows = ['111011', '101001', '111010', '001101', '110111', '101011'];
  @override
  void paint(Canvas canvas, Size size) {
    final cell = (size.width - 1.5 * 5) / 6, paint = Paint()..color = AppColors.secondary;
    for (var y = 0; y < 6; y++) {
      for (var x = 0; x < 6; x++) {
        if (_rows[y][x] == '1') canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x * (cell + 1.5), y * (cell + 1.5), cell, cell), const Radius.circular(1)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => false;
}
