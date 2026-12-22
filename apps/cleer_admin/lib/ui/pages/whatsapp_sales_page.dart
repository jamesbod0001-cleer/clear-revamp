import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

String _words(Object? s) {
  final t = '${s ?? ''}'.replaceAll('_', ' ').toLowerCase();
  return t.isEmpty ? '—' : t[0].toUpperCase() + t.substring(1);
}

/// Deals that came through WhatsApp: made with the assistant in chat, or joined and paid there.
class WhatsAppSalesPage extends StatelessWidget {
  const WhatsAppSalesPage({super.key});
  @override
  Widget build(BuildContext context) => PageScaffold(
        title: 'WhatsApp sales',
        actions: [OutlinedButton.icon(onPressed: () => context.go('/whatsapp-exceptions'), icon: const Icon(Icons.report_gmailerrorred, size: 18), label: const Text('Exceptions'))],
        subtitle: 'Deals made with the Cleer assistant in WhatsApp, or joined and paid there. Listed since this page was added: older deals carry no record of where they were made.',
        child: AdminView(view: 'whatsappSales', builder: (context, d, refresh) {
          final totals = Map<String, dynamic>.from(d['totals'] ?? {});
          final rows = [for (final r in d['rows'] as List? ?? []) Map<String, dynamic>.from(r)];
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            KitRow(perRow: 4, children: [
              KitStat(label: 'Deals through WhatsApp', value: '${totals['deals'] ?? 0}', icon: Icons.chat_outlined, tone: PillTone.info),
              KitStat(label: 'Paid', value: '${totals['paid'] ?? 0}', icon: Icons.payments_outlined),
              KitStat(label: 'Paid value', value: naira(totals['paidValue']), icon: Icons.account_balance_wallet_outlined),
              KitStat(label: 'Released to sellers', value: '${totals['released'] ?? 0}', icon: Icons.check_circle_outline, tone: PillTone.good),
            ]),
            const SizedBox(height: 12),
            if (d['partial'] == true) const Padding(padding: EdgeInsets.only(bottom: 12), child: KitBanner('Showing the newest deals only.', tone: PillTone.warn)),
            KitTile(
              title: 'Deals',
              icon: Icons.list_alt_outlined,
              child: KitTable(
                columns: const ['Code', 'Amount', 'Status', 'In chat', 'Made'],
                flex: const [3, 2, 2, 3, 2],
                empty: 'No deals have come through WhatsApp yet.',
                rows: [
                  for (final r in rows)
                    KitTableRow([
                      KitTable.cell('${r['code'] ?? '—'}', strong: true),
                      KitTable.cell(naira(r['amount'])),
                      Pill(_words(r['status']), tone: toneFor(r['status'])),
                      KitTable.cell([
                        for (final h in r['inChat'] as List? ?? []) h == 'CREATED' ? 'Made in chat' : 'Buyer joined in chat',
                        if (r['storefrontOrder'] == true) 'Shop order',
                      ].join(' · ')),
                      KitTable.cell(when(r['createdAt'] as String?), muted: true),
                    ], onTap: () => context.go('/transactions/${r['id']}')),
                ],
              ),
            ),
          ]);
        }),
      );
}
