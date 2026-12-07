// Shared look for every admin page, so they read the same way:
// a page says what it is for, then shows tiles; a tile has a title, one line of help, then facts, actions or a table.
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';

const kitCanvas = AppColors.grayComponent;
const kitInk = AppColors.grey1000;
const kitMuted = AppColors.grey600;
const kitLine = AppColors.border;

/// Background and foreground for a state. Colour never stands alone: pair it with words or an icon.
(Color, Color) kitTone(PillTone tone) => switch (tone) {
      PillTone.good => (AppColors.successLight, AppColors.success),
      PillTone.warn => (AppColors.amberTint, AppColors.amberText),
      PillTone.bad => (AppColors.errorLight, AppColors.error),
      PillTone.info => (AppColors.infoLight, AppColors.info),
      PillTone.neutral => (AppColors.surfaceSoft, AppColors.grey800),
    };

/// A white box with a title, an optional line saying what it is for, and its content.
class KitTile extends StatelessWidget {
  const KitTile({super.key, required this.title, required this.child, this.help, this.note, this.trailing, this.icon, this.tone});
  final String title;
  final String? help, note;
  final Widget? trailing;
  final IconData? icon;
  final PillTone? tone;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: kitLine),
            boxShadow: const [BoxShadow(color: AppColors.blackA04, blurRadius: 6, offset: Offset(0, 1))]),
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (icon != null) Padding(padding: const EdgeInsets.only(right: 10), child: KitIcon(icon!, tone: tone ?? PillTone.neutral)),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kitInk)),
              if (help != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(help!, style: const TextStyle(fontSize: 13, color: kitMuted, height: 1.35))),
            ])),
            if (note != null) Padding(padding: const EdgeInsets.only(left: 8), child: Text(note!, style: const TextStyle(fontSize: 12, color: kitMuted))),
            if (trailing != null) Padding(padding: const EdgeInsets.only(left: 8), child: trailing!),
          ]),
          const SizedBox(height: 14),
          child,
        ]),
      );
}

/// Icon in a soft square, coloured by state.
class KitIcon extends StatelessWidget {
  const KitIcon(this.icon, {super.key, this.tone = PillTone.neutral, this.size = 36});
  final IconData icon;
  final PillTone tone;
  final double size;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = kitTone(tone);
    return Container(width: size, height: size, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)), child: Icon(icon, size: size / 2, color: fg));
  }
}

/// One headline number. A row of these opens a page: the counts someone needs before reading any list.
class KitStat extends StatelessWidget {
  const KitStat({super.key, required this.label, required this.value, this.hint, this.icon, this.tone = PillTone.neutral, this.onTap, this.selected = false});
  final String label, value;
  final String? hint;
  final IconData? icon;
  final PillTone tone;
  final VoidCallback? onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final (_, fg) = kitTone(tone);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: selected ? AppColors.secondary : kitLine, width: selected ? 1.5 : 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 12), child: Row(children: [
          if (icon != null) Padding(padding: const EdgeInsets.only(right: 12), child: KitIcon(icon!, tone: tone)),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: kitMuted, fontWeight: FontWeight.w500)),
            const SizedBox(height: 2),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                child: Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.15, color: tone == PillTone.neutral ? kitInk : fg))),
            if (hint != null) Text(hint!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: kitMuted)),
          ])),
        ])),
      ),
    );
  }
}

/// Lays children out in equal columns on a wide screen and stacks them on a narrow one.
class KitRow extends StatelessWidget {
  const KitRow({super.key, required this.children, this.flex, this.breakAt = 760, this.perRow});
  final List<Widget> children;
  final List<int>? flex;
  final double breakAt;
  /// When set, wraps into rows of this many (halved under [breakAt], one per row under 420).
  final int? perRow;
  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    Widget line(List<Widget> items, [List<int>? f]) => IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, c) in items.indexed) ...[if (i > 0) const SizedBox(width: 12), Expanded(flex: f?[i] ?? 1, child: c)],
        ]));
    if (perRow != null) {
      final n = w < 420 ? 1 : w < breakAt ? (perRow! / 2).ceil() : perRow!;
      final rows = <Widget>[];
      for (var i = 0; i < children.length; i += n) {
        final part = children.sublist(i, (i + n).clamp(0, children.length));
        if (rows.isNotEmpty) rows.add(const SizedBox(height: 12));
        rows.add(line([...part, for (var k = part.length; k < n; k++) const SizedBox.shrink()]));
      }
      return Column(children: rows);
    }
    if (w < breakAt) return Column(children: [for (final (i, c) in children.indexed) ...[if (i > 0) const SizedBox(height: 12), c]]);
    return line(children, flex);
  }
}

/// Label and value pairs in two aligned columns.
class KitFacts extends StatelessWidget {
  const KitFacts(this.rows, {super.key, this.labelWidth = 160});
  final List<(String, Widget)> rows;
  final double labelWidth;
  static Widget text(String s) => Text(s, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: kitInk));
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (i, r) in rows.indexed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: kitLine))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: labelWidth, child: Text(r.$1, style: const TextStyle(fontSize: 13, color: kitMuted))),
              Expanded(child: r.$2),
            ]),
          ),
      ]);
}

/// One thing staff can do: its name, one sentence on what happens, and its button (or any control).
class KitAction extends StatelessWidget {
  const KitAction({super.key, required this.title, required this.text, this.button, this.onPressed, this.control, this.danger = false, this.primary = false});
  final String title, text;
  final String? button;
  final VoidCallback? onPressed;
  final Widget? control;
  final bool danger, primary;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(border: Border.all(color: kitLine), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kitInk)),
            Text(text, style: const TextStyle(fontSize: 12.5, color: kitMuted, height: 1.35)),
          ])),
          const SizedBox(width: 12),
          control ??
              (danger
                  ? OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: AppColors.error, side: const BorderSide(color: AppColors.redBorder)), onPressed: onPressed, child: Text(button!))
                  : primary
                      ? FilledButton(onPressed: onPressed, child: Text(button!))
                      : OutlinedButton(onPressed: onPressed, child: Text(button!))),
        ]),
      );
}

/// A coloured note with an icon: what state something is in, or what to do next.
class KitBanner extends StatelessWidget {
  const KitBanner(this.text, {super.key, this.tone = PillTone.info, this.icon, this.action});
  final String text;
  final PillTone tone;
  final IconData? icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = kitTone(tone);
    final mark = icon ?? switch (tone) { PillTone.good => Icons.check_circle_outline, PillTone.bad => Icons.error_outline, PillTone.warn => Icons.warning_amber_rounded, _ => Icons.info_outline };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(children: [
        Icon(mark, size: 18, color: fg),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: fg, fontWeight: FontWeight.w500, height: 1.35))),
        if (action != null) action!,
      ]),
    );
  }
}

/// Shown where a list would be when there is nothing in it.
class KitEmpty extends StatelessWidget {
  const KitEmpty(this.text, {super.key, this.icon = Icons.check_circle_outline, this.good = true});
  final String text;
  final IconData icon;
  final bool good;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 20, color: good ? AppColors.success : kitMuted),
          const SizedBox(width: 8),
          Flexible(child: Text(text, style: const TextStyle(fontSize: 13.5, color: kitMuted))),
        ]),
      );
}

/// Small capital heading inside a tile.
class KitSub extends StatelessWidget {
  const KitSub(this.text, {super.key, this.first = false});
  final String text;
  final bool first;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: first ? 0 : 18, bottom: 8),
        child: Text(text.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: kitMuted)),
      );
}

/// A row of choices, the chosen one filled. Used for a page's tabs and for filters.
class KitSwitch<T> extends StatelessWidget {
  const KitSwitch({super.key, required this.options, required this.value, required this.onChanged, this.counts = const {}});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  /// Optional number shown after a label, for "how many are waiting here".
  final Map<T, int> counts;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: kitLine)),
        padding: const EdgeInsets.all(3),
        child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final e in options.entries)
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => onChanged(e.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(color: e.key == value ? AppColors.secondary : null, borderRadius: BorderRadius.circular(6)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(e.value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: e.key == value ? Colors.white : kitMuted)),
                  if ((counts[e.key] ?? 0) > 0) Container(
                    margin: const EdgeInsets.only(left: 6), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: e.key == value ? Colors.white24 : AppColors.amberTint, borderRadius: BorderRadius.circular(10)),
                    child: Text('${counts[e.key]}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: e.key == value ? Colors.white : AppColors.amberText)),
                  ),
                ]),
              ),
            ),
        ])),
      );
}

class KitTableRow {
  const KitTableRow(this.cells, {this.onTap});
  final List<Widget> cells;
  final VoidCallback? onTap;
}

/// A table with a header row. On a narrow screen each row becomes a small labelled block, so nothing is cut off.
class KitTable extends StatelessWidget {
  const KitTable({super.key, required this.columns, required this.rows, required this.flex, this.empty});
  final List<String> columns;
  final List<int> flex;
  final List<KitTableRow> rows;
  final String? empty;
  static Widget cell(String s, {bool strong = false, bool muted = false, int lines = 2}) => Text(s, maxLines: lines, overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 13.5, fontWeight: strong ? FontWeight.w600 : FontWeight.w400, color: muted ? kitMuted : kitInk));
  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return KitEmpty(empty ?? 'Nothing here.');
    final clickable = rows.any((r) => r.onTap != null);
    if (MediaQuery.sizeOf(context).width < 760) {
      return Column(children: [
        for (final r in rows)
          InkWell(
            onTap: r.onTap,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: kitLine))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (i, cell) in r.cells.indexed)
                  Padding(padding: const EdgeInsets.only(bottom: 4), child: columns[i].isEmpty ? cell : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 110, child: Text(columns[i], style: const TextStyle(fontSize: 12, color: kitMuted))),
                    Expanded(child: Align(alignment: Alignment.centerLeft, child: cell)),
                  ])),
              ]),
            ),
          ),
      ]);
    }
    Widget line(List<Widget> cells) => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          for (final (i, cell) in cells.indexed) Expanded(flex: flex[i], child: Padding(padding: const EdgeInsets.only(right: 12), child: Align(alignment: Alignment.centerLeft, child: cell))),
          if (clickable) const SizedBox(width: 20),
        ]);
    return Column(children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(8)),
        child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: kitMuted), child: line([for (final c in columns) Text(c)])),
      ),
      for (final r in rows)
        InkWell(
          onTap: r.onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kitLine))),
            child: Stack(alignment: Alignment.centerRight, children: [
              line(r.cells),
              if (r.onTap != null) const Icon(Icons.chevron_right, size: 18, color: kitMuted),
            ]),
          ),
        ),
    ]);
  }
}
