import 'dart:math' as math;
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/ava_staff_panel.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

// Chart colours. One measure is always one colour (blue); the categorical order is fixed so a colour
// always means the same slice; red and amber are kept for "needs action" and never used for a series.
const _blue = AppColors.chartBlue;
const _series = [_blue, AppColors.chartOrange, AppColors.chartTeal, AppColors.amberBright, AppColors.chartPink];
const _other = AppColors.grey300;
const _ink = AppColors.grey1000;
const _muted = AppColors.grey600;
const _grid = AppColors.cFFE9EBEF;

final _compact = NumberFormat.compact();
String _short(num v) => v.abs() < 100000 ? naira(v) : '₦${_compact.format(v)}';
String _count(dynamic v) => NumberFormat('#,##0').format(v ?? 0);
String _dayLabel(String day) => DateFormat('d MMM').format(DateTime.parse(day));
String _words(String s) {
  if (const {'USSD', 'POS', 'QR'}.contains(s)) return s;
  final t = s.replaceAll('_', ' ').toLowerCase();
  return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
}

class OverviewPage extends HookWidget {
  const OverviewPage({super.key});
  @override
  Widget build(BuildContext context) {
    final days = useState(0);
    final loadedAt = useState(DateTime.now());
    final periods = {0: tr.allTime, 1: tr.todayPeriod, 7: tr.sevenDays, 30: tr.thirtyDays, 90: tr.ninetyDays};
    return ColoredBox(
      color: AppColors.grayComponent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Header: title on the left, the period filter on the right (wraps under the title on a phone).
          Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 10, spacing: 16, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(tr.overview, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: _ink)),
              // Admin-Overview: when these figures were read, so a stale tab is obvious.
              Text(tr.overviewUpdated(DateFormat('d MMM, h:mm a').format(loadedAt.value)), key: const Key('overview-updated'),
                style: const TextStyle(fontSize: 12, color: _muted)),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: _Slicer(options: periods, value: days.value, onChanged: (v) {
                days.value = v;
                loadedAt.value = DateTime.now();
              })),
              const SizedBox(width: 4),
              Tooltip(message: tr.analyticsPeriodDefinition, triggerMode: TooltipTriggerMode.tap,
                child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.info_outline, size: 18, color: _muted))),
            ]),
          ]),
          const SizedBox(height: 12),
          Expanded(child: AdminView(
            view: 'overview',
            params: {'days': days.value},
            builder: (context, d, refresh) => RefreshIndicator(
              onRefresh: () async {
                refresh();
                loadedAt.value = DateTime.now();
              },
              child: _Dashboard(data: Map<String, dynamic>.from(d), days: days.value, period: periods[days.value]!),
            ),
          )),
        ]),
      ),
    );
  }
}

/// "2% of paid volume": Cleer's revenue as a share of what was paid, or null when nothing was paid.
String? revenueShare(Object? revenue, Object? paid) {
  final r = (revenue as num?) ?? 0, p = (paid as num?) ?? 0;
  if (p <= 0) return null;
  final pct = r / p * 100;
  final shown = pct >= 10 ? pct.round().toString() : pct.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  return tr.overviewRevenueShare(shown);
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({required this.data, required this.days, required this.period});
  final Map<String, dynamic> data;
  final int days;
  final String period;
  @override
  Widget build(BuildContext context) {
    final m = Map<String, dynamic>.from(data['analytics']);
    final daily = [for (final r in (m['daily'] as List? ?? [])) Map<String, dynamic>.from(r)];
    final trendNote = days == 0 ? tr.overviewLast90 : period;
    List<double>? spark(String key) =>
        daily.length > 1 && daily.first[key] != null ? [for (final r in daily) (r[key] as num? ?? 0).toDouble()] : null;

    final kpis = [
      _Kpi(label: tr.agreementValue, value: _short(m['agreementValue'] ?? 0), full: naira(m['agreementValue']),
        hint: '${_count(m['agreementCount'])} ${tr.transactions.toLowerCase()}', spark: spark('value'), onTap: () => context.go('/transactions')),
      _Kpi(label: tr.successfulPaymentVolume, value: _short(m['paidVolume'] ?? 0), full: naira(m['paidVolume']),
        hint: '${_count(m['paymentCount'])} ${tr.payments.toLowerCase()}', spark: spark('paid')),
      _Kpi(label: tr.cleerRevenue, value: _short(m['cleerRevenue'] ?? 0), full: naira(m['cleerRevenue']),
        hint: revenueShare(m['cleerRevenue'], m['paidVolume']) ?? tr.excludesProcessorFees, spark: spark('revenue')),
      _Kpi(label: tr.newAccounts, value: _count(m['newUsers']), hint: period, spark: spark('users')),
    ];
    final trend = _Tile(
      title: tr.overviewTrendTitle, note: trendNote,
      child: _Trend(rows: daily),
    );
    final queue = _Tile(
      title: tr.overviewWaitingTitle, note: tr.overviewRightNow,
      child: Column(children: [
        _QueueRow(icon: Icons.gavel_outlined, label: tr.openDisputes, count: data['openDisputes'] ?? 0, tone: PillTone.bad,
          // Admin-Overview: how many are past the other side's reply time, so Cleer decides on what it has.
          detail: (data['disputesReplyOverdue'] as num? ?? 0) > 0 ? tr.overviewRepliesOverdue((data['disputesReplyOverdue'] as num).toInt()) : null,
          onTap: () => context.go('/disputes')),
        _QueueRow(icon: Icons.badge_outlined, label: tr.idReviewsWaiting, count: data['kycQueue'] ?? 0, tone: PillTone.warn, detail: tr.overviewIdDetail, onTap: () => context.go('/verification')),
        _QueueRow(icon: Icons.report_problem_outlined, label: tr.exceptions, count: data['openExceptions'] ?? 0, tone: PillTone.warn,
          detail: (data['highExceptions'] ?? 0) > 0 ? '${data['highExceptions']} ${tr.high}' : null, onTap: () => context.go('/exceptions')),
      ]),
    );
    final funnel = _Tile(title: tr.agreementFunnel, note: period, child: _Funnel(rows: [
      for (final r in (m['funnel'] as List? ?? []))
        (switch (r['stage']) { 'created' => tr.createdStage, 'accepted' => tr.acceptedStage, 'funded' => tr.fundedStage, 'ready' => tr.readyStage, _ => tr.released },
          (r['count'] as num).toDouble()),
    ]));
    final stages = {'FUNDED': tr.overviewStageFunded, 'IN_PROGRESS': tr.overviewStageInProgress, 'READY_FOR_RELEASE': tr.overviewStageReady,
      'PROCESSING_RELEASE': tr.overviewStagePaying, 'DISPUTED': tr.overviewStageDisputed};
    final counts = Map<String, dynamic>.from(data['counts'] ?? {});
    final held = _Tile(
      title: tr.fundedAgreementValue, note: tr.overviewRightNow,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_short(data['inEscrow'] ?? 0), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: _ink, height: 1.1)),
        Text(tr.operationalValueNotBankBalance, style: const TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 12),
        _Bars(sort: false, items: [
          for (final e in stages.entries)
            if (counts[e.key] != null)
              (e.value, (counts[e.key]['value'] as num).toDouble(), '${_short(counts[e.key]['value'])} · ${counts[e.key]['n']}', e.key == 'DISPUTED'),
        ]),
      ]),
    );
    List<(String, double, String, bool)> groups(String key) => [
      for (final e in Map<String, dynamic>.from(m[key] ?? {}).entries)
        (_words(e.key), (e.value['value'] as num).toDouble(), '${_short(e.value['value'])} · ${e.value['count']}', false),
    ];
    final category = _Tile(title: tr.byCategory, note: period, child: _Bars(items: groups('categories')));
    final method = _Tile(title: tr.byPaymentMethod, note: period, child: _Split(items: groups('paymentMethods')));

    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      const gap = SizedBox(width: 12, height: 12);
      Widget row(List<Widget> tiles, {List<int>? flex}) => w < 760
          ? Column(children: [for (final (i, t) in tiles.indexed) ...[if (i > 0) gap, t]])
          : IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, t) in tiles.indexed) ...[if (i > 0) gap, Expanded(flex: flex?[i] ?? 1, child: t)],
            ]));
      return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        if (w >= 1000) row(kpis) else if (w >= 520) ...[row(kpis.sublist(0, 2)), gap, row(kpis.sublist(2))] else row(kpis),
        gap,
        row([trend, held], flex: [2, 1]),
        gap,
        row([queue, funnel]),
        gap,
        row([category, method]),
        gap,
        if (data['asOf'] != null)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(tr.updated('${when(data['asOf'])}'), style: const TextStyle(fontSize: 12, color: _muted))),
        const AvaStaffPanel(risk: false),
      ]);
    });
  }
}

/// Period filter: one row of choices, the chosen one filled.
class _Slicer extends StatelessWidget {
  const _Slicer({required this.options, required this.value, required this.onChanged});
  final Map<int, String> options;
  final int value;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
    padding: const EdgeInsets.all(3),
    child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(mainAxisSize: MainAxisSize.min, children: [
      for (final e in options.entries)
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => onChanged(e.key),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(color: e.key == value ? AppColors.secondary : null, borderRadius: BorderRadius.circular(6)),
            child: Text(e.value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: e.key == value ? Colors.white : _muted)),
          ),
        ),
    ])),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.title, required this.child, this.note});
  final String title;
  final String? note;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border),
      boxShadow: const [BoxShadow(color: AppColors.blackA04, blurRadius: 6, offset: Offset(0, 1))]),
    padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _ink))),
        if (note != null) Text(note!, style: const TextStyle(fontSize: 12, color: _muted)),
      ]),
      const SizedBox(height: 14),
      child,
    ]),
  );
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.value, this.full, this.hint, this.spark, this.onTap});
  final String label, value;
  final String? full, hint;
  final List<double>? spark;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: AppColors.border)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: _muted, fontWeight: FontWeight.w500))),
          if (onTap != null) const Icon(Icons.chevron_right, size: 18, color: _muted),
        ]),
        const SizedBox(height: 6),
        Tooltip(message: full ?? value, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
          child: Text(value, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: _ink, height: 1.1)))),
        const SizedBox(height: 2),
        Text(hint ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 10),
        SizedBox(height: 34, width: double.infinity, child: spark == null ? null : CustomPaint(painter: _SparkPainter(spark!))),
      ])),
    ),
  );
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.v);
  final List<double> v;
  @override
  void paint(Canvas canvas, Size size) {
    final peak = math.max(1.0, v.reduce(math.max));
    Offset at(int i) => Offset(size.width * i / (v.length - 1), size.height - 2 - (size.height - 4) * v[i] / peak);
    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < v.length; i++) {
      line.lineTo(at(i).dx, at(i).dy);
    }
    final area = Path.from(line)..lineTo(size.width, size.height)..lineTo(0, size.height)..close();
    canvas.drawPath(area, Paint()..color = _blue.withValues(alpha: 0.10));
    canvas.drawPath(line, Paint()..color = _blue..style = PaintingStyle.stroke..strokeWidth = 1.5..strokeJoin = StrokeJoin.round);
  }
  @override
  bool shouldRepaint(_SparkPainter old) => old.v != v;
}

/// Daily trend with a switch between value and number of agreements. Hover or touch shows the day.
class _Trend extends HookWidget {
  const _Trend({required this.rows});
  final List<Map<String, dynamic>> rows;
  @override
  Widget build(BuildContext context) {
    final byCount = useState(false);
    final hover = useState<int?>(null);
    final values = [for (final r in rows) ((byCount.value ? r['count'] : r['value']) as num? ?? 0).toDouble()];
    final empty = values.every((v) => v == 0);
    String fmt(double v) => byCount.value ? _compact.format(v) : _short(v);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _Toggle(labels: [tr.overviewValueToggle, tr.overviewNumberToggle], index: byCount.value ? 1 : 0, onChanged: (i) => byCount.value = i == 1),
        const Spacer(),
        if (hover.value != null && hover.value! < rows.length)
          Flexible(child: Text('${_dayLabel('${rows[hover.value!]['day']}')} · ${naira(rows[hover.value!]['value'])} · ${rows[hover.value!]['count']} ${tr.transactions}',
            overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _ink))),
      ]),
      const SizedBox(height: 10),
      SizedBox(height: 230, child: empty
          ? Center(child: Text(tr.noAgreementsWereCreatedInThis, style: TextStyle(color: _muted)))
          : Builder(builder: (context) {
              void point(Offset p) {
                const left = 52.0;
                final plot = (context.size?.width ?? 600) - left - 8;
                final i = rows.length < 2 ? 0 : (((p.dx - left) / plot) * (rows.length - 1)).round().clamp(0, rows.length - 1);
                hover.value = i;
              }
              return MouseRegion(
                onHover: (e) => point(e.localPosition), onExit: (_) => hover.value = null,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (e) => point(e.localPosition), onHorizontalDragUpdate: (e) => point(e.localPosition),
                  child: CustomPaint(size: const Size(double.infinity, 230),
                    painter: _TrendPainter(font: DefaultTextStyle.of(context).style.fontFamily, values: values, days: [for (final r in rows) '${r['day']}'], hover: hover.value, fmt: fmt)),
                ),
              );
            })),
    ]);
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.labels, required this.index, required this.onChanged});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: AppColors.grayComponent, borderRadius: BorderRadius.circular(7)),
    padding: const EdgeInsets.all(2),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      for (final (i, l) in labels.indexed)
        InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () => onChanged(i),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: i == index ? Colors.white : null, borderRadius: BorderRadius.circular(5),
              boxShadow: i == index ? const [BoxShadow(color: AppColors.blackA08, blurRadius: 2, offset: Offset(0, 1))] : null),
            child: Text(l, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: i == index ? _ink : _muted)),
          ),
        ),
    ]),
  );
}

double _niceStep(double peak) {
  final raw = peak / 4, mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble(), f = raw / mag;
  return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10) * mag;
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({required this.font, required this.values, required this.days, required this.hover, required this.fmt});
  final String? font;
  final List<double> values;
  final List<String> days;
  final int? hover;
  final String Function(double) fmt;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 52.0, right = 8.0, top = 8.0, bottom = 22.0;
    final w = size.width - left - right, h = size.height - top - bottom;
    final peak = math.max(1.0, values.reduce(math.max));
    final step = _niceStep(peak), ticks = (peak / step).ceil(), top0 = step * ticks;
    double x(int i) => left + (values.length < 2 ? w / 2 : w * i / (values.length - 1));
    double y(double v) => top + h - h * v / top0;
    for (var t = 0; t <= ticks; t++) {
      final yy = y(step * t);
      canvas.drawLine(Offset(left, yy), Offset(size.width - right, yy), Paint()..color = t == 0 ? AppColors.grey200 : _grid..strokeWidth = 1);
      final tp = TextPainter(text: TextSpan(text: fmt(step * t), style: TextStyle(fontSize: 11, color: _muted, fontFamily: font)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, Offset(left - 8 - tp.width, yy - tp.height / 2));
    }
    // About six date labels along the bottom, always including the first and the last day.
    final every = math.max(1, (values.length / math.max(2, (w / 90).floor())).ceil());
    for (var i = 0; i < values.length; i++) {
      if (i % every != 0 && i != values.length - 1) continue;
      if (i != values.length - 1 && values.length - 1 - i < every * 0.7) continue;
      final tp = TextPainter(text: TextSpan(text: _dayLabel(days[i]), style: TextStyle(fontSize: 11, color: _muted, fontFamily: font)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, Offset((x(i) - tp.width / 2).clamp(left, size.width - tp.width), size.height - tp.height));
    }
    if (values.length == 1) {
      // One day: a single bar reads better than a lone point.
      canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTRB(x(0) - 22, y(values[0]), x(0) + 22, y(0)), topLeft: const Radius.circular(4), topRight: const Radius.circular(4)), Paint()..color = _blue);
      return;
    }
    final line = Path()..moveTo(x(0), y(values[0]));
    for (var i = 1; i < values.length; i++) {
      line.lineTo(x(i), y(values[i]));
    }
    final area = Path.from(line)..lineTo(x(values.length - 1), y(0))..lineTo(x(0), y(0))..close();
    canvas.drawPath(area, Paint()..color = _blue.withValues(alpha: 0.10));
    canvas.drawPath(line, Paint()..color = _blue..style = PaintingStyle.stroke..strokeWidth = 2..strokeJoin = StrokeJoin.round);
    final i = hover;
    if (i != null && i < values.length) {
      canvas.drawLine(Offset(x(i), top), Offset(x(i), y(0)), Paint()..color = AppColors.grey400..strokeWidth = 1);
      canvas.drawCircle(Offset(x(i), y(values[i])), 6, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(x(i), y(values[i])), 4, Paint()..color = _blue);
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.values != values || old.hover != hover;
}

/// Stages as bars from the same start, with the share of the first stage that reached each one.
class _Funnel extends StatelessWidget {
  const _Funnel({required this.rows});
  final List<(String, double)> rows;
  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty || rows.first.$2 == 0) return Text(tr.noAnalyticsData, style: const TextStyle(color: _muted));
    final first = rows.first.$2;
    return Column(children: [
      for (final (i, r) in rows.indexed)
        Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [
          SizedBox(width: 112, child: Text(r.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: _ink))),
          Expanded(child: Tooltip(
            message: '${r.$1}: ${r.$2.round()} (${(100 * r.$2 / first).round()}% of ${rows.first.$1.toLowerCase()})',
            child: _Bar(fraction: r.$2 / first, color: _blue, height: 22))),
          SizedBox(width: 44, child: Text(_count(r.$2.round()), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _ink))),
          SizedBox(width: 46, child: Text(i == 0 ? '' : '${(100 * r.$2 / first).round()}%', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: _muted))),
        ])),
    ]);
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.color, this.height = 14});
  final double fraction, height;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height, width: double.infinity,
    child: FractionallySizedBox(
      alignment: Alignment.centerLeft, widthFactor: fraction <= 0 ? 0 : fraction.clamp(0.01, 1).toDouble(),
      child: DecoratedBox(decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)))),
    ),
  );
}

/// Named amounts as horizontal bars, largest first. One measure, so one colour; `alert` rows are red with an icon.
class _Bars extends StatelessWidget {
  const _Bars({required this.items, this.sort = true});
  final List<(String, double, String, bool)> items;
  final bool sort;
  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return Text(tr.noAnalyticsData, style: const TextStyle(color: _muted));
    final rows = [...items];
    if (sort) rows.sort((a, b) => b.$2.compareTo(a.$2));
    final peak = math.max(1.0, rows.map((r) => r.$2).reduce(math.max));
    return Column(children: [
      for (final r in rows.take(8))
        Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Column(children: [
          Row(children: [
            if (r.$4) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.error_outline, size: 14, color: AppColors.error)),
            Expanded(child: Text(r.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: _ink))),
            Text(r.$3, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _ink)),
          ]),
          const SizedBox(height: 4),
          Tooltip(message: '${r.$1}: ${naira(r.$2)}', child: Container(
            decoration: BoxDecoration(color: AppColors.grayComponent, borderRadius: BorderRadius.circular(4)),
            child: _Bar(fraction: r.$2 / peak, color: r.$4 ? AppColors.error : _blue, height: 10))),
        ])),
    ]);
  }
}

/// Parts of one total: a single split bar with a legend that carries the amounts and shares.
class _Split extends StatelessWidget {
  const _Split({required this.items});
  final List<(String, double, String, bool)> items;
  @override
  Widget build(BuildContext context) {
    final sorted = [...items]..sort((a, b) => b.$2.compareTo(a.$2));
    final total = sorted.fold<double>(0, (s, r) => s + r.$2);
    if (sorted.isEmpty || total <= 0) return Text(tr.noAnalyticsData, style: const TextStyle(color: _muted));
    final rows = sorted.take(_series.length).toList();
    final rest = sorted.skip(_series.length).fold<double>(0, (s, r) => s + r.$2);
    if (rest > 0) rows.add((tr.overviewOther, rest, _short(rest), false));
    Color color(int i) => i < _series.length ? _series[i] : _other;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(borderRadius: BorderRadius.circular(4), child: SizedBox(height: 22, child: Row(children: [
        for (final (i, r) in rows.indexed)
          if (r.$2 > 0) Expanded(
            flex: math.max(1, (1000 * r.$2 / total).round()),
            child: Tooltip(message: '${r.$1}: ${naira(r.$2)} (${(100 * r.$2 / total).round()}%)',
              child: Container(margin: EdgeInsets.only(left: i == 0 ? 0 : 2), color: color(i)))),
      ]))),
      const SizedBox(height: 12),
      for (final (i, r) in rows.indexed)
        Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color(i), borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Expanded(child: Text(r.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: _ink))),
          Text(r.$3, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _ink)),
          SizedBox(width: 46, child: Text('${(100 * r.$2 / total).round()}%', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: _muted))),
        ])),
    ]);
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({required this.icon, required this.label, required this.count, required this.tone, required this.onTap, this.detail});
  final IconData icon;
  final String label;
  final num count;
  final PillTone tone;
  final String? detail;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final clear = count == 0;
    final (bg, fg) = clear ? (AppColors.successLight, AppColors.success)
        : tone == PillTone.bad ? (AppColors.errorLight, AppColors.error) : (AppColors.amberTint, AppColors.amberText);
    return InkWell(
      onTap: onTap, borderRadius: BorderRadius.circular(8),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4), child: Row(children: [
        Container(width: 36, height: 36, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
          child: Icon(clear ? Icons.check : icon, size: 18, color: fg)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: _ink)),
          Text(clear ? tr.overviewNothingWaiting : detail ?? tr.overviewOpenList, style: const TextStyle(fontSize: 12, color: _muted)),
        ])),
        Text('$count', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: clear ? _muted : fg)),
        const Icon(Icons.chevron_right, size: 18, color: _muted),
      ])),
    );
  }
}
