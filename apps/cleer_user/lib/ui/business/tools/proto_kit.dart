// Building blocks for the Business tools screens. Sizes, radii and colours are taken one for one from the
// "Cleer Seller Tools" prototype so each screen can be compared against it side by side.
import 'dart:math' as math;

import 'package:cleer/ui/common/page_note.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/widgets/on_mint.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

abstract final class PC {
  static const navy = AppColors.secondary;
  static const mint = AppColors.primary;
  static const ink = AppColors.grey1000;
  static const slate = AppColors.grey600;
  static const mute = AppColors.grey500;
  static const line = AppColors.outline;
  static const line2 = AppColors.brandLine;
  static const chip = AppColors.border;
  static const soft = AppColors.grayComponent;
  static const hair = AppColors.surfaceSoft;
  static const page = AppColors.background;
  static const greenBg = AppColors.green100;
  static const green = AppColors.green700;
  static const greenInk = AppColors.green1000;
  static const greenText = AppColors.green850;
  static const redBg = AppColors.errorLight;
  static const redLine = AppColors.redBorder;
  static const red = AppColors.error;
  static const redInk = AppColors.error;
  static const redText = AppColors.error;
  static const amberBg = AppColors.amberTint;
  static const amberLine = AppColors.goldTint;
  static const amber = AppColors.amberStrong;
  static const amberInk = AppColors.warning;
  static const blueBg = AppColors.infoLight;
  static const blue = AppColors.blue700;
  static const blueInk = AppColors.blue800;
  // Second-line text on a hero card. Heroes are mint now, so both are navy ink (lighter).
  static const navySub = AppColors.onHeroSoft;
  static const navyText = AppColors.onHeroSoft;
  static const heroTile = AppColors.onHeroTile;
  static const brand = AppColors.brandDeep;
  static const brandTint = AppColors.brandTint;
  static const sky = AppColors.primaryBlueLight;
  static const peach = AppColors.goldTint;
  static const dash = AppColors.blue300;
}

/// Text style by pixel size, like the prototype's inline styles. Letter spacing is given in em.
TextStyle pt(
  double size, {
  FontWeight w = FontWeight.w400,
  Color c = PC.ink,
  double? h,
  double ls = 0,
}) =>
    // 1.3 is the browser's normal line height for Rethink Sans, which the prototype relies on.
    TextStyle(
      fontSize: size,
      fontWeight: w,
      color: c,
      height: h ?? 1.3,
      letterSpacing: ls * size,
    );

const w5 = FontWeight.w500, w6 = FontWeight.w600, w7 = FontWeight.w700;

String naira(num n) {
  final s = n.round().abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '${n < 0 ? '-' : ''}₦$b';
}

/// The prototype's bottom toast.
void say(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: PC.navy,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        duration: const Duration(milliseconds: 3200),
        content: Row(
          children: [
            const PhosphorIcon(
              PhosphorIconsFill.checkCircle,
              color: PC.mint,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: pt(14, c: PC.page, h: 1.4)),
            ),
          ],
        ),
      ),
    );
}

/// One tool screen: back arrow and title, scrolling body, optional footer bar.
class PScreen extends StatelessWidget {
  const PScreen({
    super.key,
    required this.title,
    this.tag,
    this.tagGreen = false,
    this.trailing,
    required this.children,
    this.footer,
    this.gap = 14,
    this.noteId,
    this.note,
  });

  /// A one-sentence note on what the page is for, shown first and closable (see [PageNote]).
  final String? noteId, note;
  final String title;
  final String? tag, trailing;
  final bool tagGreen;
  final List<Widget> children;
  final List<Widget>? footer;
  final double gap;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: PC.page,
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                child: Row(
                  children: [
                    InkResponse(
                      onTap: () => Navigator.of(context).maybePop(),
                      radius: 22,
                      child: const PhosphorIcon(
                        PhosphorIconsRegular.arrowLeft,
                        size: 22,
                        color: PC.ink,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: pt(17, w: w6),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (tag != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: tagGreen ? PC.greenBg : PC.chip,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          tag!,
                          style: pt(
                            12,
                            w: w6,
                            c: tagGreen ? PC.green : PC.slate,
                          ),
                        ),
                      ),
                    ],
                    if (trailing != null)
                      Text(trailing!, style: pt(13, c: PC.slate)),
                    if (noteId != null) PageNoteHelpButton(id: noteId!),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(18),
                  itemCount: children.length,
                  separatorBuilder: (_, _) => SizedBox(height: gap),
                  // The note sits above the first item and takes its own space with it when closed.
                  itemBuilder: (_, i) => i == 0 && noteId != null && note != null
                      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [PageNote(id: noteId!, text: note!, bottomGap: gap), children[0]])
                      : children[i],
                ),
              ),
              if (footer != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: PC.chip)),
                  ),
                  child: Row(
                    children: [
                      for (final (i, f) in footer!.indexed) ...[
                        if (i > 0) const SizedBox(width: 10),
                        f,
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

enum PBtnKind { mint, mintBusy, navy, outline, grey, greyMuted, greenSoft }

/// 54px footer button. Wrap in [Expanded] via [expand] (default) to fill the footer row.
class PBtn extends StatelessWidget {
  const PBtn(
    this.label, {
    super.key,
    this.icon,
    this.trailingIcon,
    this.onTap,
    this.kind = PBtnKind.mint,
    this.size = 15,
    this.height = 54,
    this.radius = 12,
    this.expand = true,
    this.spin = false,
  });
  final String label;
  final IconData? icon, trailingIcon;
  final VoidCallback? onTap;
  final PBtnKind kind;
  final double size, height, radius;
  final bool expand, spin;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (kind) {
      PBtnKind.mint => (PC.mint, PC.navy, null),
      PBtnKind.mintBusy => (AppColors.brandLine, PC.navy, null),
      PBtnKind.navy => (PC.navy, Colors.white, null),
      PBtnKind.outline => (Colors.white, AppColors.brandDeep, AppColors.brandDeep),
      PBtnKind.grey => (PC.chip, PC.navy, null),
      PBtnKind.greyMuted => (PC.chip, kindMuted, null),
      PBtnKind.greenSoft => (PC.greenBg, PC.green, null),
    };
    final child = Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: border == null ? BorderSide.none : BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  spin
                      ? PSpin(size: size + 3, color: fg)
                      : PhosphorIcon(icon!, size: size + 3, color: fg),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: pt(size, w: w6, c: fg),
                  ),
                ),
                if (trailingIcon != null) ...[
                  const SizedBox(width: 8),
                  PhosphorIcon(trailingIcon!, size: size + 3, color: fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return expand ? Expanded(child: child) : child;
  }

  static const kindMuted = PC.slate;
}

/// 54px square outline button (restart).
class PSquareBtn extends StatelessWidget {
  const PSquareBtn(this.icon, {super.key, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: PC.line2),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        width: 54,
        height: 54,
        child: Center(child: PhosphorIcon(icon, size: 20, color: PC.ink)),
      ),
    ),
  );
}

/// Mint summary card at the top of most screens. Content on it is navy ink: use [PC.navyText] and [PC.navySub]
/// for second-line text, [PC.heroTile] for inner tiles, never white or mint text.
class PHero extends StatelessWidget {
  const PHero({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.all(18),
    this.gap = 8,
    this.radius = 20,
  });
  final List<Widget> children;
  final EdgeInsets padding;
  final double gap, radius;
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: HeroCard.decoration(radius: radius),
    // Anything without its own colour (a button, link, icon or spinner) takes navy ink, which reads on mint.
    child: OnMint(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) SizedBox(height: gap),
            c,
          ],
        ],
      ),
    ),
  );
}

enum PTone { green, red, amber, grey, blue }

/// Result or note box: tinted background, optional icon, title and body.
class PNote extends StatelessWidget {
  const PNote({
    super.key,
    this.tone = PTone.green,
    this.icon,
    this.title,
    this.body,
    this.extra,
    this.border = false,
    this.spin = false,
    this.padding = const EdgeInsets.all(14),
    this.bodySize = 13,
  });
  final PTone tone;
  final IconData? icon;
  final String? title, body, extra;
  final bool border, spin;
  final EdgeInsets padding;
  final double bodySize;
  @override
  Widget build(BuildContext context) {
    final (bg, ic, tc, bc, bd) = switch (tone) {
      PTone.green => (
        PC.greenBg,
        PC.green,
        PC.greenInk,
        PC.greenText,
        PC.greenBg,
      ),
      PTone.red => (PC.redBg, PC.red, PC.redInk, PC.redText, PC.redLine),
      PTone.amber => (
        PC.amberBg,
        PC.amber,
        PC.amberInk,
        PC.amberInk,
        PC.amberLine,
      ),
      PTone.grey => (PC.soft, PC.slate, PC.slate, PC.slate, PC.soft),
      PTone.blue => (PC.blueBg, PC.blue, PC.navy, PC.blueInk, PC.blueBg),
    };
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Text(
            title!,
            style: pt(15, w: w6, c: tc),
          ),
        if (title != null && body != null) const SizedBox(height: 4),
        if (body != null)
          Text(
            body!,
            style: pt(
              bodySize,
              c: title == null && tone == PTone.grey ? PC.slate : bc,
              h: 1.45,
            ),
          ),
        if (extra != null) ...[
          const SizedBox(height: 6),
          Text(extra!, style: pt(12, c: bc)),
        ],
      ],
    );
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: border ? Border.all(color: bd) : null,
      ),
      child: icon == null
          ? text
          : Row(
              crossAxisAlignment: title == null
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                spin
                    ? PSpin(size: title == null ? 20 : 22, color: ic)
                    : PhosphorIcon(
                        icon!,
                        size: title == null ? 20 : 22,
                        color: ic,
                      ),
                SizedBox(width: title == null ? 10 : 12),
                Expanded(child: text),
              ],
            ),
    );
  }
}

/// Green-tint-when-selected pill used for business types, areas and segments.
class PPill extends StatelessWidget {
  const PPill(
    this.label, {
    super.key,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: selected ? PC.brandTint : PC.chip,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: selected ? PC.brand : PC.chip),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Text(
          label,
          style: pt(13, w: w6, c: selected ? PC.brand : PC.navy),
        ),
      ),
    ),
  );
}

class PPills extends StatelessWidget {
  const PPills({
    super.key,
    required this.labels,
    required this.index,
    required this.onPick,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final (i, l) in labels.indexed)
        PPill(l, selected: i == index, onTap: () => onPick(i)),
    ],
  );
}

/// White rounded card with hairline dividers between rows.
class PList extends StatelessWidget {
  const PList({
    super.key,
    required this.rows,
    this.border = PC.line,
    this.radius = 14,
  });
  final List<Widget> rows;
  final Color border;
  final double radius;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final (i, r) in rows.indexed)
          DecoratedBox(
            decoration: BoxDecoration(
              border: i == rows.length - 1
                  ? null
                  : const Border(bottom: BorderSide(color: PC.hair)),
            ),
            child: r,
          ),
      ],
    ),
  );
}

/// White bordered box.
class PBox extends StatelessWidget {
  const PBox({
    super.key,
    required this.child,
    this.onTap,
    this.border = PC.line,
    this.borderWidth = 1,
    this.color = Colors.white,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    this.radius = 14,
  });
  final Widget child;
  final VoidCallback? onTap;
  final Color border, color;
  final double borderWidth, radius;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: border, width: borderWidth),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// The prototype's switch: 46 by 28, green when on.
class PToggle extends StatelessWidget {
  const PToggle(this.on, {super.key});
  final bool on;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 150),
    width: 46,
    height: 28,
    padding: const EdgeInsets.all(3),
    alignment: on ? Alignment.centerRight : Alignment.centerLeft,
    decoration: BoxDecoration(
      color: on ? PC.green : PC.line2,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Container(
      width: 22,
      height: 22,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
    ),
  );
}

class PAvatar extends StatelessWidget {
  const PAvatar(
    this.initials, {
    super.key,
    this.bg = PC.chip,
    this.fg = PC.navy,
    this.size = 38,
  });
  final String initials;
  final Color bg, fg;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
    child: Text(
      initials,
      style: pt(size >= 38 ? 13 : 12, w: w7, c: fg),
    ),
  );
}

/// Diagonal grey stripes standing in for a photo or map, as in the prototype.
class PStripe extends StatelessWidget {
  const PStripe({
    super.key,
    this.height,
    this.width,
    this.label,
    this.icon,
    this.radius = 14,
    this.band = 10,
  });
  final double? height, width;
  final String? label;
  final IconData? icon;
  final double radius, band;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: CustomPaint(
      painter: _StripePainter(band),
      child: SizedBox(
        height: height,
        width: width ?? double.infinity,
        child: label == null
            ? null
            : Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      PhosphorIcon(icon!, size: 18, color: PC.mute),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      label!,
                      textAlign: TextAlign.center,
                      style: pt(12, c: PC.mute, h: 1.6),
                    ),
                  ],
                ),
              ),
      ),
    ),
  );
}

class _StripePainter extends CustomPainter {
  const _StripePainter(this.band);
  final double band;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = PC.soft);
    final paint = Paint()
      ..color = PC.chip
      ..strokeWidth = band
      ..isAntiAlias = true;
    final step = band * 2 * math.sqrt2;
    for (var x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(
        Offset(x, size.height + band),
        Offset(x + size.height + band * 2, -band),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_StripePainter old) => old.band != band;
}

/// Row in a vertical timeline: marker with a line under it, then content.
class PStep extends StatelessWidget {
  const PStep({
    super.key,
    required this.marker,
    required this.child,
    this.last = false,
    this.minLine = 16,
    this.opacity = 1,
  });
  final Widget marker, child;
  final bool last;
  final double minLine, opacity;
  @override
  Widget build(BuildContext context) => Opacity(
    opacity: opacity,
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              marker,
              if (!last)
                Expanded(
                  child: Container(
                    width: 2,
                    constraints: BoxConstraints(minHeight: minLine),
                    color: PC.line,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : minLine - 4),
              child: child,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Stage row content: label and note on the left, amount on the right.
class PStageText extends StatelessWidget {
  const PStageText({
    super.key,
    required this.label,
    required this.note,
    this.amount,
  });
  final String label, note;
  final String? amount;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: pt(14, w: w6)),
            const SizedBox(height: 2),
            Text(note, style: pt(13, c: PC.slate)),
          ],
        ),
      ),
      if (amount != null) ...[
        const SizedBox(width: 8),
        Text(amount!, style: pt(14, w: w6)),
      ],
    ],
  );
}

/// Marker for a staged payment: done, current or upcoming.
Widget stageMarker(int index, int current, {double size = 22}) => PhosphorIcon(
  index < current
      ? PhosphorIconsFill.checkCircle
      : (index == current
            ? PhosphorIconsFill.circleDashed
            : PhosphorIconsRegular.circle),
  size: size,
  color: index < current ? PC.green : (index == current ? PC.brand : PC.line2),
);

/// Rotating circle-notch, the prototype's "working" indicator.
class PSpin extends HookWidget {
  const PSpin({super.key, this.size = 20, this.color = PC.slate});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final c = useAnimationController(
      duration: const Duration(milliseconds: 900),
    );
    useEffect(() {
      c.repeat();
      return null;
    }, const []);
    return RotationTransition(
      turns: c,
      child: PhosphorIcon(
        PhosphorIconsBold.circleNotch,
        size: size,
        color: color,
      ),
    );
  }
}

/// Three outcome choices in a row (booking, deliver work).
class PChoices extends StatelessWidget {
  const PChoices({super.key, required this.items, this.columns = 3});
  final List<(IconData icon, Color color, String label, VoidCallback onTap)>
  items;
  final int columns;
  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, it) in items.indexed) ...[
          if (i > 0) SizedBox(width: columns == 3 ? 8 : 10),
          Expanded(
            child: PBox(
              onTap: it.$4,
              border: PC.line2,
              padding: EdgeInsets.all(columns == 3 ? 12 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PhosphorIcon(it.$1, size: 22, color: it.$2),
                  const SizedBox(height: 6),
                  Text(it.$3, style: pt(columns == 3 ? 13 : 14, w: w6, h: 1.3)),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// Label on the left, value on the right.
class PKV extends StatelessWidget {
  const PKV(
    this.k,
    this.v, {
    super.key,
    this.size = 14,
    this.bold = false,
    this.padding = EdgeInsets.zero,
  });
  final String k, v;
  final double size;
  final bool bold;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Row(
      children: [
        Expanded(
          child: Text(
            k,
            style: pt(
              size,
              w: bold ? w6 : FontWeight.w400,
              c: bold ? PC.ink : PC.slate,
            ),
          ),
        ),
        Text(
          v,
          style: pt(size, w: bold ? w7 : w6, c: bold ? PC.navy : PC.ink),
        ),
      ],
    ),
  );
}
