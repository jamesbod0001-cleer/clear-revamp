import 'package:cleer_admin/ui/widgets/ava_staff_panel.dart';
import 'dart:math' as math;
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';

class OverviewPage extends HookWidget {
  const OverviewPage({super.key});
  @override
  Widget build(BuildContext context) {
    final days = useState(0);
    return PageScaffold(
      title: tr.overview,
      child: Column(
        children: [
          DropdownButtonFormField<int>(
            initialValue: days.value,
            decoration: InputDecoration(
              labelText: tr.analyticsRange,
              border: const OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem(value: 0, child: Text(tr.allTime)),
              DropdownMenuItem(value: 1, child: Text(tr.todayPeriod)),
              DropdownMenuItem(value: 7, child: Text(tr.sevenDays)),
              DropdownMenuItem(value: 30, child: Text(tr.thirtyDays)),
              DropdownMenuItem(value: 90, child: Text(tr.ninetyDays)),
            ],
            onChanged: (value) {
              if (value != null) days.value = value;
            },
          ),
          const SizedBox(height: 16),
          Expanded(
            child: AdminView(
              view: 'overview',
              params: {'days': days.value},
              builder: (context, d, refresh) {
                final metrics = Map<String, dynamic>.from(d['analytics']);
                final daily = List<Map>.from(metrics['daily']);
                final funnel = List<Map>.from(metrics['funnel']);
                return RefreshIndicator(
                  onRefresh: () async => refresh(),
                  child: ListView(
                    children: [
                      const AvaStaffPanel(risk: false),
                      if (d['asOf'] != null)
                        Text('Updated: ${d['asOf']}', style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 16),
                      Text(
                        tr.analyticsPeriodDefinition,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, bounds) => GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: bounds.maxWidth > 1100
                              ? 4
                              : bounds.maxWidth > 600
                              ? 2
                              : 1,
                          childAspectRatio: bounds.maxWidth < 600 ? 2.0 : 2.7,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          children: [
                            Kpi(
                              label: tr.agreementValue,
                              value: naira(metrics['agreementValue']),
                              hint:
                                  '${metrics['agreementCount']} ${tr.transactions}',
                              onTap: () => context.go('/transactions'),
                            ),
                            Kpi(
                              label: tr.successfulPaymentVolume,
                              value: naira(metrics['paidVolume']),
                              hint: '${metrics['paymentCount']} ${tr.payments}',
                            ),
                            Kpi(
                              label: tr.cleerRevenue,
                              value: naira(metrics['cleerRevenue']),
                              hint: tr.excludesProcessorFees,
                            ),
                            Kpi(
                              label: tr.newAccounts,
                              value: '${metrics['newUsers']}',
                            ),
                            Kpi(
                              label: tr.fundedAgreementValue,
                              value: naira(d['inEscrow']),
                              hint: tr.operationalValueNotBankBalance,
                              onTap: () => context.go('/transactions'),
                            ),
                            Kpi(
                              label: tr.openDisputes,
                              value: '${d['openDisputes']}',
                              alert: (d['openDisputes'] ?? 0) > 0,
                              onTap: () => context.go('/disputes'),
                            ),
                            Kpi(
                              label: tr.idReviewsWaiting,
                              value: '${d['kycQueue']}',
                              onTap: () => context.go('/verification'),
                            ),
                            Kpi(
                              label: tr.exceptions,
                              value: '${d['openExceptions']}',
                              hint: '${d['highExceptions']} ${tr.high}',
                              onTap: () => context.go('/exceptions'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Section(
                        title: days.value == 0
                            ? tr.agreementTrend90Days
                            : tr.agreementValueByDay,
                        child: _VolumeChart(rows: daily),
                      ),
                      const SizedBox(height: 16),
                      Section(
                        title: tr.agreementFunnel,
                        child: Column(
                          children: [
                            for (final row in funnel)
                              _BarRow(
                                label: switch (row['stage']) {
                                  'created' => tr.createdStage,
                                  'accepted' => tr.acceptedStage,
                                  'funded' => tr.fundedStage,
                                  'ready' => tr.readyStage,
                                  _ => tr.released,
                                },
                                value: '${row['count']}',
                                fraction:
                                    (row['count'] as num) /
                                    math.max(
                                      1,
                                      metrics['agreementCount'] as num,
                                    ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Section(
                        title: tr.byCategory,
                        child: _Breakdown(
                          values: Map<String, dynamic>.from(
                            metrics['categories'],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Section(
                        title: tr.byPaymentMethod,
                        child: _Breakdown(
                          values: Map<String, dynamic>.from(
                            metrics['paymentMethods'],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _VolumeChart extends StatelessWidget {
  const _VolumeChart({required this.rows});
  final List<Map> rows;
  @override
  Widget build(BuildContext context) {
    final peak = rows.fold<double>(
      1,
      (v, r) => math.max(v, (r['value'] as num).toDouble()),
    );
    return LayoutBuilder(
      builder: (context, bounds) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          height: 230,
          width: math.max(bounds.maxWidth, rows.length * 22.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final row in rows)
                Expanded(
                  child: Tooltip(
                    message:
                        '${row['day']} · ${naira(row['value'])} · ${row['count']}',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            height: 180 * (row['value'] as num) / peak,
                            decoration: BoxDecoration(
                              color: AppColors.secondary,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 8),
                          RotatedBox(
                            quarterTurns: 3,
                            child: Text(
                              '${row['day']}'.substring(5),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.values});
  final Map<String, dynamic> values;
  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return Text(tr.noAnalyticsData);
    final total = values.values.fold<double>(
      0,
      (sum, v) => sum + (v['value'] as num).toDouble(),
    );
    return Column(
      children: [
        for (final entry in values.entries)
          _BarRow(
            label: entry.key.replaceAll('_', ' '),
            value: '${naira(entry.value['value'])} · ${entry.value['count']}',
            fraction: total <= 0 ? 0 : (entry.value['value'] as num) / total,
          ),
      ],
    );
  }
}

class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.label,
    required this.value,
    required this.fraction,
  });
  final String label, value;
  final double fraction;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text(value),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: fraction.clamp(0, 1),
          minHeight: 7,
          borderRadius: BorderRadius.circular(4),
        ),
      ],
    ),
  );
}
