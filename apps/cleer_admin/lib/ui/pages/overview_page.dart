import 'dart:math' as math;
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/ava_staff_panel.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/download/file_save.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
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

/// "+12% vs prev." for a figure against the same number of days just before, or null when there is nothing to compare.
/// [lowerIsBetter] turns the colour around (a shorter time to release is good).
(String, bool)? versusPrevious(num? now, num? before, {bool lowerIsBetter = false}) {
  if (now == null || before == null) return null;
  if (before == 0) return now == 0 ? ('0% vs prev.', true) : ('New vs prev.', !lowerIsBetter);
  final pct = (now - before) / before * 100;
  final shown = pct.abs() >= 10 ? pct.round().abs().toString() : pct.abs().toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  final sign = pct > 0 ? '+' : pct < 0 ? '−' : '';
  return ('$sign$shown% vs prev.', lowerIsBetter ? pct <= 0 : pct >= 0);
}

/// Hours as the console shows a waiting time: minutes under an hour, days from two days.
String hoursText(num? h) {
  if (h == null) return 'Not tracked yet';
  if (h < 1) return '${(h * 60).round()} min';
  if (h < 48) return '${h.toStringAsFixed(h < 10 ? 1 : 0).replaceFirst(RegExp(r'\.0$'), '')} h';
  return '${(h / 24).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')} days';
}

/// The stage pair that loses the largest share of deals, as a sentence, or null when nothing is lost.
String? biggestDrop(List<(String, double)> rows) {
  (String, String, double, double)? worst;
  for (var i = 1; i < rows.length; i++) {
    final before = rows[i - 1].$2, after = rows[i].$2;
    if (before <= 0 || after >= before) continue;
    final lost = (before - after) / before;
    if (worst == null || lost > worst.$3) worst = (rows[i - 1].$1, rows[i].$1, lost, before - after);
  }
  if (worst == null) return null;
  return 'Biggest drop: ${worst.$1} → ${worst.$2.toLowerCase()} (−${(worst.$3 * 100).round()}%, ${_count(worst.$4.round())} deals)';
}

String _csvCell(Object? v) {
  final t = '${v ?? ''}';
  return RegExp(r'[",\n]').hasMatch(t) ? '"${t.replaceAll('"', '""')}"' : t;
}

/// The figures shown for the period, as CSV: section, measure, value, previous period.
String overviewCsv(Map<String, dynamic> data, Map<String, dynamic>? insights, String period) {
  final m = Map<String, dynamic>.from(data['analytics'] ?? {});
  final prev = m['previous'] == null ? null : Map<String, dynamic>.from(m['previous']);
  final rows = <List<Object?>>[['Section', 'Measure', 'Value', 'Previous period'], ['Report', 'Period', period, ''], ['Report', 'Read at', data['asOf'], '']];
  void kpi(String label, String key) => rows.add(['KPIs', label, m[key], prev?[key]]);
  kpi('Agreement value (NGN)', 'agreementValue'); kpi('Agreements', 'agreementCount'); kpi('Paid volume (NGN)', 'paidVolume'); kpi('Payments', 'paymentCount');
  kpi('Cleer fees charged (NGN)', 'cleerRevenue'); kpi('Provider charges (NGN)', 'gatewayFees'); kpi('New accounts', 'newUsers'); kpi('Avg. time to release (hours)', 'avgReleaseHours');
  rows.addAll([['Right now', 'Open transactions', data['openTransactions'], ''], ['Right now', 'Waiting on buyer', data['waitingOnBuyer'], ''], ['Right now', 'Awaiting review', data['awaitingReview'], ''],
    ['Right now', 'Open disputes', data['openDisputes'], ''], ['Right now', 'Held in deals (NGN)', data['inEscrow'], '']]);
  for (final f in m['funnel'] as List? ?? []) { rows.add(['Agreement funnel', f['stage'], f['count'], '']); }
  for (final (key, label) in [('categories', 'By category'), ('paymentMethods', 'By payment method')]) {
    for (final e in Map<String, dynamic>.from(m[key] ?? {}).entries) { rows.add([label, e.key, e.value['value'], '']); }
  }
  for (final d in m['daily'] as List? ?? []) { rows.add(['Daily released / held (NGN)', d['day'], '${d['released'] ?? 0} / ${d['held'] ?? 0}', '']); }
  final i = insights;
  if (i != null) {
    final fees = i['fees'] == null ? null : Map<String, dynamic>.from(i['fees']);
    if (fees != null) {
      for (final (k, l) in [('charged', 'Fees charged'), ('providerCharges', 'Provider charges'), ('vat', 'VAT'), ('messageCost', 'Message costs'), ('feesWaived', 'Fees waived (free first deals)'), ('left', 'Left for Cleer')]) {
        rows.add(['Fees and what they cost (NGN)', l, fees[k] ?? 'Not tracked yet', '']);
      }
    }
    if (i['signup'] != null) { for (final st in i['signup']['stages'] as List) { rows.add(['Sign-up funnel', st['stage'], st['count'], '']); } }
    for (final dm in i['deliveries'] as List? ?? []) { rows.add(['Delivery methods', dm['method'], '${dm['count']} (code used ${dm['codeUsed']})', '']); }
    if (i['disputes'] != null) { for (final r in i['disputes']['byReason'] as List) { rows.add(['Disputes by reason', r['name'], r['count'], '']); } }
    for (final c in i['cities'] as List? ?? []) { rows.add(['Top cities (deliveries)', c['name'], c['count'], '']); }
    if (i['topSellers'] != null) { for (final t in i['topSellers'] as List) { rows.add(['Top sellers (released NGN)', (t['seller'] as Map?)?['name'] ?? t['sellerId'], t['value'], '']); } }
    final ops = Map<String, dynamic>.from(i['operations'] ?? {});
    for (final (k, l) in [('payoutSuccessRate', 'Payout success rate (%)'), ('medianPayoutMinutes', 'Median payout time (min)'), ('cardFailureRate', 'Card payment failure rate (%)'),
        ('medianFirstReplyMinutes', 'Support first reply (min)'), ('fraudBlocked', 'Fraud blocked (NGN)'), ('inactive30', 'Users inactive 30d+')]) {
      rows.add(['Operations health', l, ops[k] ?? 'Not tracked yet', '']);
    }
  }
  return rows.map((r) => r.map(_csvCell).join(',')).join('\n');
}

class _Dashboard extends ConsumerWidget {
  const _Dashboard({required this.data, required this.days, required this.period});
  final Map<String, dynamic> data;
  final int days;
  final String period;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = Map<String, dynamic>.from(data['analytics']);
    final prev = m['previous'] == null ? null : Map<String, dynamic>.from(m['previous']);
    final daily = [for (final r in (m['daily'] as List? ?? [])) Map<String, dynamic>.from(r)];
    final trendNote = days == 0 ? tr.overviewLast90 : period;
    final session = ref.watch(sessionProvider).value;
    List<double>? spark(String key) =>
        daily.length > 1 && daily.first[key] != null ? [for (final r in daily) (r[key] as num? ?? 0).toDouble()] : null;
    (String, bool)? vs(String key, {bool lower = false}) => prev == null ? null : versusPrevious(m[key] as num?, prev[key] as num?, lowerIsBetter: lower);

    final kpis = [
      _Kpi(label: tr.agreementValue, value: _short(m['agreementValue'] ?? 0), full: naira(m['agreementValue']), delta: vs('agreementValue'),
        hint: '${_count(m['agreementCount'])} ${tr.transactions.toLowerCase()}', spark: spark('value'), onTap: () => context.go('/transactions')),
      _Kpi(label: tr.successfulPaymentVolume, value: _short(m['paidVolume'] ?? 0), full: naira(m['paidVolume']), delta: vs('paidVolume'),
        hint: '${_count(m['paymentCount'])} ${tr.payments.toLowerCase()}', spark: spark('paid')),
      _Kpi(label: 'Cleer fees charged', value: _short(m['cleerRevenue'] ?? 0), full: naira(m['cleerRevenue']), delta: vs('cleerRevenue'),
        hint: revenueShare(m['cleerRevenue'], m['paidVolume']) ?? tr.excludesProcessorFees, spark: spark('revenue')),
      _Kpi(label: tr.newAccounts, value: _count(m['newUsers']), hint: period, spark: spark('users'), delta: vs('newUsers')),
      _Kpi(key: const Key('kpi-release-time'), label: 'Avg. time to release', value: hoursText(m['avgReleaseHours'] as num?), delta: vs('avgReleaseHours', lower: true),
        hint: m['avgReleaseHours'] == null ? 'No deal paid and released in this period' : 'Paid → released · ${_count(m['releasedCount'])} deals'),
    ];
    final trend = _Tile(
      title: tr.overviewTrendTitle, note: trendNote,
      child: _Trend(rows: daily),
    );
    final idQueue = (data['kycQueue'] as num? ?? 0).toInt(), biz = data['businessChecks'] as num?, chats = data['supportWaiting'] as num?;
    final queue = _Tile(
      title: tr.overviewWaitingTitle, note: tr.overviewRightNow,
      child: Column(children: [
        _QueueRow(key: const Key('tile-open-transactions'), icon: Icons.swap_horiz, label: 'Open transactions', count: data['openTransactions'] ?? 0, tone: PillTone.warn,
          detail: '${_count(data['waitingOnBuyer'] ?? 0)} waiting on buyer', onTap: () => context.go('/transactions')),
        _QueueRow(key: const Key('tile-awaiting-review'), icon: Icons.badge_outlined, label: 'Awaiting review', count: data['awaitingReview'] ?? idQueue, tone: PillTone.warn,
          detail: '$idQueue ID · ${biz ?? '—'} business · ${chats ?? '—'} support',
          onTap: () => context.go(session?.can('kyc.review') == true ? '/verification' : '/support')),
        _QueueRow(icon: Icons.gavel_outlined, label: tr.openDisputes, count: data['openDisputes'] ?? 0, tone: PillTone.bad,
          // Admin-Overview: how many are past the other side's reply time, so Cleer decides on what it has.
          detail: (data['disputesReplyOverdue'] as num? ?? 0) > 0 ? tr.overviewRepliesOverdue((data['disputesReplyOverdue'] as num).toInt()) : null,
          onTap: () => context.go('/disputes')),
        _QueueRow(icon: Icons.report_problem_outlined, label: tr.exceptions, count: data['openExceptions'] ?? 0, tone: PillTone.warn,
          detail: (data['highExceptions'] ?? 0) > 0 ? '${data['highExceptions']} ${tr.high}' : null, onTap: () => context.go('/exceptions')),
      ]),
    );
    final funnelRows = [
      for (final r in (m['funnel'] as List? ?? []))
        (switch (r['stage']) { 'created' => tr.createdStage, 'accepted' => tr.acceptedStage, 'funded' => tr.fundedStage, 'ready' => tr.readyStage, _ => tr.released },
          (r['count'] as num).toDouble()),
    ];
    final drop = biggestDrop(funnelRows);
    final funnel = _Tile(title: tr.agreementFunnel, note: period, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Funnel(rows: funnelRows),
      if (drop != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(drop, key: const Key('funnel-drop'), style: const TextStyle(fontSize: 12.5, color: AppColors.amberText, fontWeight: FontWeight.w600))),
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
    final volume = _Tile(title: 'Released vs held, by day', note: trendNote, child: _VolumeBars(rows: daily));

    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      const gap = SizedBox(width: 12, height: 12);
      Widget row(List<Widget> tiles, {List<int>? flex}) => w < 760
          ? Column(children: [for (final (i, t) in tiles.indexed) ...[if (i > 0) gap, t]])
          : IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, t) in tiles.indexed) ...[if (i > 0) gap, Expanded(flex: flex?[i] ?? 1, child: t)],
            ]));
      return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        Align(alignment: Alignment.centerRight, child: OutlinedButton.icon(
          key: const Key('overview-export'),
          icon: const Icon(Icons.download_outlined, size: 18), label: const Text('Export report'),
          onPressed: () => _exportReport(context, ref, data, days, period),
        )),
        gap,
        if (w >= 1000) row(kpis) else if (w >= 520) ...[row(kpis.sublist(0, 2)), gap, row(kpis.sublist(2))] else row(kpis),
        gap,
        row([trend, held], flex: [2, 1]),
        gap,
        row([queue, funnel]),
        gap,
        row([volume, category, method], flex: [2, 1, 1]),
        gap,
        _Insights(days: days, period: period),
        gap,
        const _ActivityFeed(),
        gap,
        if (data['asOf'] != null)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(tr.updated('${when(data['asOf'])}'), style: const TextStyle(fontSize: 12, color: _muted))),
        const AvaStaffPanel(risk: false),
      ]);
    });
  }
}

Future<void> _exportReport(BuildContext context, WidgetRef ref, Map<String, dynamic> data, int days, String period) async {
  final insights = ref.read(viewProvider(vk('overviewInsights', {'days': days}))).value;
  final csv = overviewCsv(data, insights == null ? null : Map<String, dynamic>.from(insights), period);
  final name = 'cleer-overview-${period.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv';
  if (saveTextFile(name, csv, 'text/csv')) return;
  // Not in a browser: show the report to copy.
  await showDialog<void>(context: context, builder: (d) => AlertDialog(
    title: const Text('Overview report (CSV)'),
    content: SizedBox(width: 560, height: 360, child: SingleChildScrollView(child: SelectableText(csv, style: const TextStyle(fontSize: 12, fontFamily: 'monospace')))),
    actions: [
      TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: csv)), child: const Text('Copy')),
      FilledButton(onPressed: () => Navigator.pop(d), child: Text(tr.close)),
    ],
  ));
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
  const _Tile({super.key, required this.title, required this.child, this.note});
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
  const _Kpi({super.key, required this.label, required this.value, this.full, this.hint, this.spark, this.onTap, this.delta});
  final String label, value;
  final String? full, hint;
  /// "% vs prev." and whether the change is good (green) or not (red).
  final (String, bool)? delta;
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
        if (delta != null) Text(delta!.$1, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: delta!.$2 ? AppColors.success : AppColors.error)),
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
  const _QueueRow({super.key, required this.icon, required this.label, required this.count, required this.tone, required this.onTap, this.detail});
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

/// Per day: value released to sellers (blue) and value still held (orange), of the deals made that day.
class _VolumeBars extends HookWidget {
  const _VolumeBars({required this.rows});
  final List<Map<String, dynamic>> rows;
  @override
  Widget build(BuildContext context) {
    final hover = useState<int?>(null);
    double v(Map r, String k) => (r[k] as num? ?? 0).toDouble();
    final empty = rows.every((r) => v(r, 'released') + v(r, 'held') == 0);
    final total = rows.fold<double>(0, (s, r) => s + v(r, 'released')), heldNow = rows.fold<double>(0, (s, r) => s + v(r, 'held'));
    final h = hover.value;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 14, runSpacing: 4, children: [
        _Legend(color: _series[0], label: 'Released ${_short(total)}'),
        _Legend(color: _series[1], label: 'Held ${_short(heldNow)}'),
        if (h != null && h < rows.length)
          Text('${_dayLabel('${rows[h]['day']}')}: ${naira(v(rows[h], 'released'))} released · ${naira(v(rows[h], 'held'))} held',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _ink)),
      ]),
      const SizedBox(height: 10),
      SizedBox(height: 170, child: empty
          ? Center(child: Text(tr.noAnalyticsData, style: const TextStyle(color: _muted)))
          : LayoutBuilder(builder: (context, box) {
              void point(Offset p) => hover.value = rows.isEmpty ? null : (p.dx / box.maxWidth * rows.length).floor().clamp(0, rows.length - 1);
              return MouseRegion(onHover: (e) => point(e.localPosition), onExit: (_) => hover.value = null,
                child: GestureDetector(onTapDown: (e) => point(e.localPosition), child: CustomPaint(size: Size(box.maxWidth, 170),
                  painter: _StackPainter([for (final r in rows) (v(r, 'released'), v(r, 'held'))], hover.value))));
            })),
      const SizedBox(height: 6),
      const Text('Of the deals made each day: how much is already with the seller and how much is still held.', style: TextStyle(fontSize: 12, color: _muted)),
    ]);
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
    const SizedBox(width: 6),
    Text(label, style: const TextStyle(fontSize: 12.5, color: _ink)),
  ]);
}

class _StackPainter extends CustomPainter {
  _StackPainter(this.v, this.hover);
  final List<(double, double)> v;
  final int? hover;
  @override
  void paint(Canvas canvas, Size size) {
    final peak = math.max(1.0, v.map((e) => e.$1 + e.$2).reduce(math.max));
    final slot = size.width / v.length, bar = math.max(1.0, slot * 0.7);
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), Paint()..color = AppColors.grey200);
    for (final (i, (released, held)) in v.indexed) {
      final x = i * slot + (slot - bar) / 2;
      final hr = size.height * released / peak, hh = size.height * held / peak;
      final dim = hover != null && hover != i ? 0.45 : 1.0;
      canvas.drawRect(Rect.fromLTWH(x, size.height - hr, bar, hr), Paint()..color = _series[0].withValues(alpha: dim));
      canvas.drawRect(Rect.fromLTWH(x, size.height - hr - hh, bar, hh), Paint()..color = _series[1].withValues(alpha: dim));
    }
  }
  @override
  bool shouldRepaint(_StackPainter old) => old.v != v || old.hover != hover;
}

const _notTracked = 'Not tracked yet';
String _mins(num? m) => m == null ? _notTracked : hoursText(m / 60);
String _pct(num? p) => p == null ? _notTracked : '${p.toString().replaceFirst(RegExp(r'\.0$'), '')}%';
String _reason(Object? s) => switch ('$s') {
  'CODE_NOT_ENTERED' => 'Code never entered', 'NIN_NOT_FOUND' => 'NIN not found', 'NAME_MISMATCH' => 'Name did not match', 'LIVENESS_FAILED' => 'Selfie check failed',
  'NIN_IN_USE' => 'NIN already used', 'POSSIBLE_DUPLICATE' => 'Possible duplicate', 'FACE_CHECK_UNAVAILABLE' => 'Face check unavailable', 'MANUAL_REVIEW' => 'Sent to a person',
  'RELEASE_TO_SELLER' => 'Released to seller', 'REFUND_BUYER' => 'Refunded buyer', 'SPLIT' => 'Split', 'DISMISSED' => 'Dismissed', 'OPEN' => 'Still open',
  _ => _words('$s'),
};

/// Rows of "label ……… value" for a panel.
class _Lines extends StatelessWidget {
  const _Lines(this.rows, {this.empty});
  final List<(String, String)> rows;
  final String? empty;
  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return Text(empty ?? tr.noAnalyticsData, style: const TextStyle(color: _muted));
    return Column(children: [
      for (final (label, value) in rows)
        Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: _ink))),
          Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: value == _notTracked ? _muted : _ink)),
        ])),
    ]);
  }
}

/// Admin-Overview panels worked out on the server from the records (cached a few minutes). A panel the reader's role
/// may not see comes back empty and is not shown.
class _Insights extends StatelessWidget {
  const _Insights({required this.days, required this.period});
  final int days;
  final String period;
  @override
  Widget build(BuildContext context) => AdminView(view: 'overviewInsights', params: {'days': days}, builder: (context, raw, _) {
    final d = Map<String, dynamic>.from(raw);
    Map<String, dynamic>? map(String k) => d[k] == null ? null : Map<String, dynamic>.from(d[k]);
    List<Map<String, dynamic>> list(Object? v) => [for (final r in v as List? ?? []) Map<String, dynamic>.from(r)];
    final tiles = <Widget>[];
    final fees = map('fees');
    if (fees != null) {
      final msgs = fees['messages'] == null ? null : Map<String, dynamic>.from(fees['messages']);
      tiles.add(_Tile(key: const Key('panel-fees'), title: 'Fees and what they cost', note: period, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Lines([
          ('Fees charged', naira(fees['charged'])),
          ('− Provider charges', naira(fees['providerCharges'])),
          ('− VAT (${((fees['vatRate'] as num) * 100).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')}% of the fee)', naira(fees['vat'])),
          ('− Messages (${msgs == null ? '—' : '${_count(msgs['sms'])} texts × ₦${fees['smsNgn']}, ${_count(msgs['whatsapp'])} WhatsApp × ₦${fees['whatsappNgn']}'})',
            fees['messageCost'] == null ? _notTracked : naira(fees['messageCost'])),
          ('= Left for Cleer', naira(fees['left'])),
          ('Free first deals (fees not charged)', naira(fees['feesWaived'])),
        ]),
        const SizedBox(height: 8),
        Text('Fee rule: ${fees['rule']}', style: const TextStyle(fontSize: 12, color: _muted)),
        const Text('Messages count activity texts and WhatsApp notices; sign-in code texts are not recorded yet. Free first deals are shown, not taken off: their provider charge is already counted above.',
          style: TextStyle(fontSize: 12, color: _muted)),
      ])));
    }
    final signup = map('signup');
    if (signup != null) {
      final names = {'phone': 'Phone entered', 'code': 'Code confirmed', 'ninFound': 'NIN found', 'selfieMatched': 'Selfie matched', 'accountCreated': 'Account created'};
      final stages = [for (final st in list(signup['stages'])) (names[st['stage']] ?? '${st['stage']}', (st['count'] as num).toDouble())];
      tiles.add(_Tile(key: const Key('panel-signup'), title: 'Sign-up funnel', note: period, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Funnel(rows: stages),
        if (biggestDrop(stages) case final drop?) Padding(padding: const EdgeInsets.only(top: 8), child: Text(drop.replaceFirst('deals', 'people'), style: const TextStyle(fontSize: 12.5, color: AppColors.amberText, fontWeight: FontWeight.w600))),
        const SizedBox(height: 10),
        const KitSub('Why people stopped'),
        _Lines([for (final f in list(signup['failures']).take(6)) (_reason(f['name']), _count(f['count']))], empty: 'Nobody stopped at a check.'),
      ])));
    } else if (d.containsKey('signup') && d['signup'] == null && d['accountsWithoutNin'] != null) {
      tiles.add(const _Tile(title: 'Sign-up funnel', child: Text('Not available: the sign-up directory could not be read.', style: TextStyle(color: _muted))));
    }
    final deliveries = list(d['deliveries']);
    tiles.add(_Tile(key: const Key('panel-deliveries'), title: 'Delivery methods and code use', note: period, child: _Lines([
      for (final r in deliveries) ('${_words('${r['method']}')} · ${_count(r['count'])}', r['count'] == 0 ? '—' : 'code used ${((r['codeUsed'] as num) / (r['count'] as num) * 100).round()}%'),
    ], empty: 'No deliveries in this period.')));
    final nin = map('accountsWithoutNin');
    if (nin != null) {
      tiles.add(_Tile(key: const Key('panel-no-nin'), title: 'Accounts without NIN', note: tr.overviewRightNow, child: _Lines([
        ('Accounts without a verified ID', _count(nin['total'])), ('Asked to verify (notified)', _count(nin['notified'])),
        ('Verified since they were asked', _count(nin['verifiedSinceAsked'])), ('Frozen or suspended', _count(nin['frozen'])),
      ])));
    }
    final disputes = map('disputes');
    if (disputes != null) {
      tiles.add(_Tile(key: const Key('panel-disputes'), title: 'Disputes by reason and outcome', note: period, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Bars(items: [for (final r in list(disputes['byReason'])) (_reason(r['name']), (r['count'] as num).toDouble(), _count(r['count']), false)]),
        const SizedBox(height: 10),
        _Split(items: [for (final r in list(disputes['outcomes'])) (_reason(r['name']), (r['count'] as num).toDouble(), _count(r['count']), false)]),
      ])));
    }
    tiles.add(_Tile(key: const Key('panel-cities'), title: 'Top cities', note: 'Delivery drop-off state · $period',
      child: _Lines([for (final c in list(d['cities'])) ('${c['name']}', '${_count(c['count'])} deliveries')], empty: 'No delivery addresses in this period.')));
    if (d['topSellers'] != null) {
      tiles.add(_Tile(key: const Key('panel-sellers'), title: 'Top sellers', note: 'Released · $period', child: _Lines([
        for (final t in list(d['topSellers'])) ('${(t['seller'] as Map?)?['name'] ?? 'Seller'} · ${_count(t['count'])} deals', _short(t['value'] as num)),
      ], empty: 'No deal made in this period has been released yet.')));
    }
    final ops = map('operations') ?? {};
    tiles.add(_Tile(key: const Key('panel-ops'), title: 'Operations health', note: period, child: _Lines([
      ('Payout success rate', _pct(ops['payoutSuccessRate'] as num?)),
      ('Median payout time', _mins(ops['medianPayoutMinutes'] as num?)),
      ('Card payment failure rate', _pct(ops['cardFailureRate'] as num?)),
      ('Support first reply (median)', _mins(ops['medianFirstReplyMinutes'] as num?)),
      ('Fraud blocked amount', ops['fraudBlocked'] == null ? _notTracked : naira(ops['fraudBlocked'] as num)),
      ('Users with no deal in 30+ days', _count(ops['inactive30'])),
    ])));
    final cappedList = [for (final c in d['capped'] as List? ?? []) '$c'];
    return LayoutBuilder(builder: (context, box) {
      final perRow = box.maxWidth >= 1000 ? 3 : box.maxWidth >= 640 ? 2 : 1;
      final rows = <Widget>[];
      for (var i = 0; i < tiles.length; i += perRow) {
        final part = tiles.sublist(i, math.min(i + perRow, tiles.length));
        if (rows.isNotEmpty) rows.add(const SizedBox(height: 12));
        rows.add(perRow == 1 ? part.first : IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (j, t) in part.indexed) ...[if (j > 0) const SizedBox(width: 12), Expanded(child: t)],
          for (var k = part.length; k < perRow; k++) ...[const SizedBox(width: 12), const Expanded(child: SizedBox.shrink())],
        ])));
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ...rows,
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(
          'Panels worked out ${when(d['computedAt'] as String?)} from the records${cappedList.isEmpty ? '' : ' (some sources were too large and were read in part: ${cappedList.join(', ')})'}.',
          style: const TextStyle(fontSize: 12, color: _muted))),
      ]);
    });
  });
}

const _feedChips = {null: 'All', 'TRANSACTIONS': 'Transactions', 'PAYMENTS': 'Payments', 'STOREFRONTS': 'Storefronts', 'SIGNUP_ID': 'Sign-up & ID', 'SUPPORT': 'Support', 'RISK': 'Risk', 'STAFF': 'Staff'};
const _feedIcons = {'TRANSACTIONS': Icons.swap_horiz, 'PAYMENTS': Icons.payments_outlined, 'STOREFRONTS': Icons.storefront_outlined, 'SIGNUP_ID': Icons.badge_outlined,
  'SUPPORT': Icons.support_agent, 'RISK': Icons.shield_outlined, 'STAFF': Icons.groups_outlined};

/// Where an activity line opens, from the view that shows its record.
String? feedLink(Map<String, dynamic> item) {
  final id = item['target'];
  if (id == null) return null;
  return switch (item['view']) {
    'transaction' => '/transactions/$id', 'disputes' => '/disputes/$id', 'support' => '/support/$id', 'customers' => '/customers/$id',
    'kycQueue' => '/verification', 'exceptions' => '/exceptions', 'riskAssessments' => '/risk', 'team' => '/team', 'stores' => '/stores', _ => null,
  };
}

/// Live activity: what just happened across Cleer, newest first, filtered by kind. Refreshes on live changes.
class _ActivityFeed extends HookWidget {
  const _ActivityFeed();
  @override
  Widget build(BuildContext context) {
    final cat = useState<String?>(null);
    return _Tile(key: const Key('activity-feed'), title: 'Live activity', note: 'Last 7 days', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final e in _feedChips.entries)
          ChoiceChip(label: Text(e.value), selected: cat.value == e.key, onSelected: (_) => cat.value = e.key, visualDensity: VisualDensity.compact),
      ]),
      const SizedBox(height: 10),
      SizedBox(height: 320, child: AdminView(view: 'activityFeed', params: {if (cat.value != null) 'category': cat.value}, builder: (context, d, _) {
        final items = [for (final r in d['items'] as List? ?? []) Map<String, dynamic>.from(r)];
        if (items.isEmpty) return const Center(child: Text('Nothing has happened here in the last 7 days.', style: TextStyle(color: _muted)));
        return ListView.separated(
          itemCount: items.length,
          separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.grey200),
          itemBuilder: (context, i) {
            final it = items[i], link = feedLink(it);
            return ListTile(
              dense: true, contentPadding: EdgeInsets.zero,
              leading: Icon(_feedIcons[it['cat']] ?? Icons.circle_outlined, size: 18, color: _muted),
              title: Text('${it['text']}', style: const TextStyle(fontSize: 13, color: _ink)),
              subtitle: Text('${_feedChips[it['cat']] ?? ''} · ${when(it['at'] as String?)}', style: const TextStyle(fontSize: 12, color: _muted)),
              trailing: it['amount'] == null ? null : Text(naira(it['amount'] as num), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _ink)),
              onTap: link == null ? null : () => context.go(link),
            );
          },
        );
      })),
    ]));
  }
}
