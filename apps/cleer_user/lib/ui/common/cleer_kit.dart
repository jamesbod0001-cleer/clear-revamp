import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// Small building blocks shared by the prototype-parity screens, so chips, tiles, cards and
/// banners look the same everywhere. Solid app colours and vector icons only: nothing is
/// scaled, faded or drawn over an image, so every label and icon stays sharp.
enum KitTone { info, good, warn, bad, neutral }

({Color bg, Color fg, Color bd, Color icon}) kitTone(KitTone t) => switch (t) {
      KitTone.info => (bg: AppColors.infoLight, fg: AppColors.blue800, bd: AppColors.blue200, icon: AppColors.blue700),
      KitTone.good => (bg: AppColors.successLight, fg: AppColors.success, bd: AppColors.green200, icon: AppColors.green700),
      KitTone.warn => (bg: AppColors.amberTint, fg: AppColors.warning, bd: AppColors.warningLight, icon: AppColors.amberStrong),
      KitTone.bad => (bg: AppColors.errorLight, fg: AppColors.cFF5C0F11, bd: AppColors.redBorder, icon: AppColors.error),
      KitTone.neutral => (bg: AppColors.grayComponent, fg: AppColors.grey800, bd: AppColors.outline, icon: AppColors.grey600),
    };

/// Pill choice: mint tint with a green outline when selected, white with a soft outline otherwise.
class KitChip extends StatelessWidget {
  const KitChip({super.key, required this.label, required this.selected, required this.onTap, this.icon, this.badge});
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.brandDeep : AppColors.grey800;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.brandTint : Colors.white,
        shape: StadiumBorder(side: BorderSide(color: selected ? AppColors.brandDeep : AppColors.outline, width: selected ? 1.5 : 1)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[PhosphorIcon(icon!, size: 12, color: fg), const Gap(5)],
              Text(label, style: TextStyle(fontSize: 12, fontWeight: selected ? FontWeight.w700 : FontWeight.w600, height: 1.2, color: fg)),
              if (badge != null && badge!.isNotEmpty) ...[
                const Gap(6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: selected ? AppColors.brandDeep : AppColors.error, borderRadius: BorderRadius.circular(10)),
                  child: Text(badge!, style: context.typo.labelSmall.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Wrapping row of chips.
class KitChips extends StatelessWidget {
  const KitChips({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: children);
}

/// Segmented switch on a soft grey track (Shop / Reviews / About…).
class KitSegments<T> extends StatelessWidget {
  const KitSegments({super.key, required this.items, required this.value, required this.onChanged});
  final List<(T, String, IconData?)> items;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: AppColors.cFFE9EBEF, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          for (final (v, label, icon) in items)
            Expanded(
              child: Semantics(
                button: true,
                selected: v == value,
                child: Material(
                  color: v == value ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => onChanged(v),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        if (icon != null) ...[PhosphorIcon(icon, size: 15, color: v == value ? AppColors.brandDeep : AppColors.grey600), const Gap(5)],
                        Flexible(
                          child: Text(label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.typo.labelMedium.copyWith(fontSize: 12, letterSpacing: 0, color: v == value ? AppColors.brandDeep : AppColors.grey600, fontWeight: v == value ? FontWeight.w700 : FontWeight.w600)),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// White card with the standard outline.
class KitCard extends StatelessWidget {
  const KitCard({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.borderColor, this.color, this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final Color? borderColor, color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: color ?? Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: borderColor ?? AppColors.outline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      );
}

/// Rounded square holding an icon.
class KitIconBox extends StatelessWidget {
  const KitIconBox(this.icon, {super.key, this.bg = AppColors.brandTint, this.fg = AppColors.brandDeep, this.size = 40});
  final IconData icon;
  final Color bg, fg;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * .28)),
        child: Center(child: PhosphorIcon(icon, size: size * .5, color: fg)),
      );
}

/// The head of a page that states one thing: an icon tile, the statement, and a line or two under it, centred.
/// [caution] is the amber tile the design uses for something the person must decide about. [tileColor] and
/// [iconColor] set the tile for the pages that are neither (good news in green, a refusal in red).
class KitPageHead extends StatelessWidget {
  const KitPageHead({super.key, required this.icon, required this.title, required this.body, this.caution = true, this.tileColor, this.iconColor});
  final IconData icon;
  final String title, body;
  final bool caution;
  final Color? tileColor, iconColor;
  @override
  Widget build(BuildContext context) => Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: tileColor ?? (caution ? AppColors.amberTint : AppColors.brandTint), borderRadius: BorderRadius.circular(20)),
            child: Center(child: PhosphorIcon(icon, size: 32, color: iconColor ?? (caution ? AppColors.amberText : AppColors.secondary))),
          ),
          const Gap(14),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(title, textAlign: TextAlign.center, style: context.typo.titleLarge.copyWith(fontSize: 22, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.secondary)),
          ),
          const Gap(8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(body, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.grey800)),
          ),
        ],
      );
}

/// Selectable option tile (delivery method, format…).
class KitOptionTile extends StatelessWidget {
  const KitOptionTile({super.key, required this.icon, required this.title, this.subtitle, required this.selected, required this.onTap, this.trailing});
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? AppColors.brandTint : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: selected ? AppColors.brandDeep : AppColors.outline, width: selected ? 2 : 1),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                PhosphorIcon(icon, size: 22, color: selected ? AppColors.brandDeep : AppColors.grey600),
                const Gap(10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(title, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
                    if (subtitle != null) Text(subtitle!, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                  ]),
                ),
                if (trailing != null) trailing! else if (selected) PhosphorIcon(PhosphorIconsFill.checkCircle, size: 18, color: AppColors.brandDeep),
              ]),
            ),
          ),
        ),
      );
}

/// Coloured notice with an icon. Used for tips, warnings and blocked states.
class KitBanner extends StatelessWidget {
  const KitBanner({super.key, required this.text, this.title, this.tone = KitTone.info, this.icon, this.action, this.onAction});
  final String text;
  final String? title;
  final KitTone tone;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final t = kitTone(tone);
    final i = icon ??
        switch (tone) {
          KitTone.good => PhosphorIconsFill.checkCircle,
          KitTone.warn => PhosphorIconsFill.warning,
          KitTone.bad => PhosphorIconsFill.warningOctagon,
          _ => PhosphorIconsFill.info,
        };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.bd)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PhosphorIcon(i, size: 20, color: t.icon),
        const Gap(10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (title != null) Text(title!, style: context.typo.labelMedium.copyWith(color: t.fg, fontWeight: FontWeight.w700)),
            Text(text, style: context.typo.bodySmall.copyWith(color: t.fg, height: 1.4)),
            if (action != null) ...[
              const Gap(6),
              InkWell(
                onTap: onAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(action!, style: context.typo.labelMedium.copyWith(color: t.icon, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// A tinted note with an icon and no outline: navy on the brand tint by default, amber for a caution.
class KitNote extends StatelessWidget {
  const KitNote({super.key, required this.text, this.icon, this.caution = false});
  final String text;
  final IconData? icon;
  final bool caution;
  @override
  Widget build(BuildContext context) {
    final fg = caution ? AppColors.amberText : AppColors.secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: caution ? AppColors.amberTint : AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PhosphorIcon(icon ?? (caution ? PhosphorIconsFill.warning : PhosphorIconsFill.info), size: 18, color: fg),
        const Gap(10),
        Expanded(child: Text(text, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.45, fontWeight: FontWeight.w400, color: fg))),
      ]),
    );
  }
}

/// Numbered steps under one heading, in one card.
class KitSteps extends StatelessWidget {
  const KitSteps({super.key, required this.heading, required this.steps, this.stepKeyPrefix});
  final String heading;

  /// Each step's title and the line under it.
  final List<(String, String)> steps;

  /// When set, step n carries the key `<prefix>-n`.
  final String? stepKeyPrefix;
  @override
  Widget build(BuildContext context) => KitCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(heading, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
          for (final (i, (title, body)) in steps.indexed)
            Padding(
              key: stepKeyPrefix == null ? null : Key('$stepKeyPrefix-${i + 1}'),
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
                  child: Text('${i + 1}', style: context.typo.bodySmall.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.secondary)),
                ),
                const Gap(12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                    // A step that needs no second line has none.
                    if (body.isNotEmpty) Text(body, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.4, fontWeight: FontWeight.w400, color: AppColors.grey700)),
                  ]),
                ),
              ]),
            ),
        ]),
      );
}

/// One line of a [KitFacts] card: what it is on the left, its value on the right.
class KitFact {
  const KitFact(this.label, this.value, {this.highlight = false, this.goodValue = false});
  final String label, value;

  /// The whole line in green and bold: the one the screen is about.
  final bool highlight;

  /// Only the value in green.
  final bool goodValue;
}

/// Facts in one card, label left and value right.
class KitFacts extends StatelessWidget {
  const KitFacts({super.key, required this.facts, this.fontSize = 14});
  final List<KitFact> facts;
  final double fontSize;
  @override
  Widget build(BuildContext context) => KitCard(
        child: Column(children: [
          for (final (i, f) in facts.indexed) ...[
            if (i > 0) const Gap(8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(
                  f.label,
                  style: context.typo.bodySmall.copyWith(
                    fontSize: fontSize,
                    height: 1.45,
                    fontWeight: f.highlight ? FontWeight.w600 : FontWeight.w400,
                    color: f.highlight ? AppColors.success : AppColors.grey600,
                  ),
                ),
              ),
              const Gap(12),
              Flexible(
                child: Text(
                  f.value,
                  textAlign: TextAlign.end,
                  style: context.typo.bodySmall.copyWith(
                    fontSize: fontSize,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: f.highlight || f.goodValue ? AppColors.success : AppColors.grey1000,
                  ),
                ),
              ),
            ]),
          ],
        ]),
      );
}

/// "Add packing photo" style proof tile: outlined until done, then green with a tick.
class KitProofTile extends StatelessWidget {
  const KitProofTile({super.key, required this.icon, required this.title, required this.subtitle, required this.done, required this.onTap, this.busy = false});
  final IconData icon;
  final String title, subtitle;
  final bool done, busy;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => CustomPaint(
        foregroundPainter: done ? null : const _KitDashPainter(),
        child: Material(
          color: done ? AppColors.successLight : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: done ? const BorderSide(color: AppColors.green200) : BorderSide.none),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                if (busy)
                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2))
                else
                  PhosphorIcon(done ? PhosphorIconsFill.checkCircle : icon, size: 20, color: done ? AppColors.green700 : AppColors.secondary),
                const Gap(10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
                    Text(subtitle, style: const TextStyle(fontSize: 11, height: 1.35, color: AppColors.grey600)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _KitDashPainter extends CustomPainter {
  const _KitDashPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(.5), const Radius.circular(12)));
    final paint = Paint()
      ..color = AppColors.blue300
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_KitDashPainter old) => false;
}

class KitLabel extends StatelessWidget {
  const KitLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// One "rule" line: small coloured icon and a sentence.
class KitRule extends StatelessWidget {
  const KitRule(this.text, {super.key, this.tone = KitTone.info});
  final String text;
  final KitTone tone;
  @override
  Widget build(BuildContext context) {
    final t = kitTone(tone);
    final icon = switch (tone) { KitTone.good => PhosphorIconsFill.checkCircle, KitTone.warn => PhosphorIconsFill.warning, KitTone.bad => PhosphorIconsFill.xCircle, _ => PhosphorIconsFill.info };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: PhosphorIcon(icon, size: 16, color: t.icon)),
        const Gap(8),
        Expanded(child: Text(text, style: context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.4))),
      ]),
    );
  }
}

/// Row of figures split by hairlines (Sales · Rating · On time…).
class KitStats extends StatelessWidget {
  const KitStats({super.key, required this.items});
  final List<(String value, String label)> items;
  @override
  Widget build(BuildContext context) => KitCard(
        padding: EdgeInsets.zero,
        child: IntrinsicHeight(
          child: Row(children: [
            for (final (i, it) in items.indexed) ...[
              if (i > 0) const VerticalDivider(width: 1, color: AppColors.surfaceSoft),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(it.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.titleMedium.copyWith(color: AppColors.grey1000)),
                    const Gap(2),
                    Text(it.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, fontSize: 11)),
                  ]),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// Small status pill.
class KitPill extends StatelessWidget {
  const KitPill(this.text, {super.key, this.tone = KitTone.info, this.icon});
  final String text;
  final KitTone tone;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final t = kitTone(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[PhosphorIcon(icon!, size: 12, color: t.icon), const Gap(4)],
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelSmall.copyWith(color: t.fg, fontSize: 11, fontWeight: FontWeight.w600))),
      ]),
    );
  }
}

/// Switch row with a title and helper line.
class KitSwitchRow extends StatelessWidget {
  const KitSwitchRow({super.key, required this.title, this.subtitle, required this.value, required this.onChanged});
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
            if (subtitle != null) Text(subtitle!, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          ]),
        ),
        Switch.adaptive(value: value, onChanged: onChanged, activeTrackColor: AppColors.brandDeep),
      ]);
}

/// Mint primary button used at the bottom of prototype flows; soft green-grey when not ready.
/// [navy] is kept for callers but no longer changes the colour: every main button is mint (7 Dec 2026).
/// While busy it is the same grey with a dark spinner: the theme's mint spinner cannot be seen on grey.
class KitPrimaryButton extends StatelessWidget {
  const KitPrimaryButton({super.key, required this.label, required this.onPressed, this.busy = false, this.icon, this.navy = false});
  final String label;
  final VoidCallback? onPressed;
  final bool busy, navy;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.secondary,
            disabledBackgroundColor: AppColors.cFFE4E7EC,
            disabledForegroundColor: AppColors.grey600,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: busy ? null : onPressed,
          child: busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.grey800))
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) ...[PhosphorIcon(icon!, size: 18), const Gap(8)],
                  Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
                ]),
        ),
      );
}
