import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key});
  @override
  Widget build(BuildContext context) => PageScaffold(
        title: 'Overview',
        subtitle: 'Last 30 days',
        child: ViewBuilder(view: 'overview', params: const {'days': 30}, builder: (context, d, refresh) {
          final c = Map<String, dynamic>.from(d['counts']);
          int n(String s) => (c[s]?['n'] ?? 0) as int;
          num v(String s) => (c[s]?['value'] ?? 0) as num;
          return RefreshIndicator(
            onRefresh: () async => refresh(),
            child: ListView(children: [
              GridView.count(
                shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: MediaQuery.sizeOf(context).width > 1200 ? 4 : 2, childAspectRatio: 2.4, mainAxisSpacing: 12, crossAxisSpacing: 12,
                children: [
                  Kpi(label: 'In escrow now', value: naira(d['inEscrow']), hint: '${n('FUNDED') + n('IN_PROGRESS') + n('READY_FOR_RELEASE') + n('DISPUTED')} agreements', onTap: () => context.go('/transactions')),
                  Kpi(label: 'Released', value: naira(v('RELEASED')), hint: '${n('RELEASED')} agreements', onTap: () => context.go('/transactions')),
                  Kpi(label: 'Open disputes', value: '${d['openDisputes']}', alert: (d['openDisputes'] ?? 0) > 0, onTap: () => context.go('/disputes')),
                  Kpi(label: 'ID reviews waiting', value: '${d['kycQueue']}', onTap: () => context.go('/verification')),
                  Kpi(label: 'Exceptions', value: '${d['openExceptions']}', hint: '${d['highExceptions']} high', alert: (d['highExceptions'] ?? 0) > 0, onTap: () => context.go('/exceptions')),
                  Kpi(label: 'Awaiting release', value: '${n('READY_FOR_RELEASE')}', hint: naira(v('READY_FOR_RELEASE')), onTap: () => context.go('/transactions')),
                  Kpi(label: 'In delivery', value: '${n('IN_PROGRESS')}', onTap: () => context.go('/deliveries')),
                  Kpi(label: 'Dispute rate', value: '${((n('DISPUTED') / ((n('RELEASED') + n('DISPUTED')).clamp(1, 1 << 30))) * 100).toStringAsFixed(1)}%'),
                ],
              ),
            ]),
          );
        }),
      );
}
