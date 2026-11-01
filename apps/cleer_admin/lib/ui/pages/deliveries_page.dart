import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _cols = ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'ISSUE'];

/// Live deliveries by status, filterable by method. Stale = no event for 24h.
class DeliveriesPage extends HookWidget {
  DeliveriesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final method = useState('ALL');
    return PageScaffold(
      title: tr.deliveries,
      actions: [SegmentedButton<String>(segments: [ButtonSegment(value: 'ALL', label: Text(tr.all)), ButtonSegment(value: 'COURIER', label: Text(tr.courier)), ButtonSegment(value: 'RIDER', label: Text(tr.rider)), ButtonSegment(value: 'BUS', label: Text(tr.bus)), ButtonSegment(value: 'MEETUP', label: Text(tr.meetup3f300))], selected: {method.value}, onSelectionChanged: (s) => method.value = s.first)],
      child: AdminView(view: 'deliveries', builder: (context, d, refresh) {
        final m = Map<String, dynamic>.from(d);
        return RefreshIndicator(onRefresh: () async => refresh(), child: ListView(children: [
          for (final col in _cols) ...[
            Builder(builder: (context) {
              final rows = List<Map>.from(m[col] ?? []).where((s) => method.value == 'ALL' || s['method'] == method.value).toList();
              if (rows.isEmpty) return const SizedBox.shrink();
              return Padding(padding: const EdgeInsets.only(bottom: 12), child: Section(title: '$col (${rows.length})', child: Column(children: [
                for (final s in rows)
                  Builder(builder: (_) {
                    final last = s['lastLocationAt'] ?? s['createdAt'];
                    final stale = last != null && DateTime.now().difference(DateTime.parse(last)).inHours >= 24 && col != 'DELIVERED';
                    return ListTile(
                      dense: true, contentPadding: EdgeInsets.zero,
                      onTap: () => context.go('/deliveries/${s['id']}'),
                      leading: Icon(switch (s['method']) { 'RIDER' => Icons.two_wheeler, 'BUS' => Icons.directions_bus, 'MEETUP' => Icons.handshake_outlined, _ => Icons.local_shipping_outlined }),
                      title: Text(switch (s['method']) { 'BUS' => '${s['busCompany']} · ${s['waybillNumber']} → ${s['destinationPark']}', 'RIDER' => '${s['riderName']} · ${s['riderPhone']}', 'COURIER' => '${s['provider']}', _ => tr.meetup3f300 }),
                      subtitle: Text(tr.lastUpdate('${when(last)}')),
                      trailing: Wrap(spacing: 6, children: [
                        if (s['method'] == 'BUS' && s['hasPackingVideo'] != true) Pill(tr.noPackingVideo),
                        if (stale) Pill(tr.noUpdate24h, tone: PillTone.bad),
                      ]),
                    );
                  }),
              ])));
            }),
          ],
        ]));
      }),
    );
  }
}

class ShipmentDetailPage extends HookConsumerWidget {
  const ShipmentDetailPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reveal = useState(false);
    final revealReason = useState<String?>(null);
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: tr.delivery,
      actions: [
        if (s?.can('pii.reveal') == true) TextButton(onPressed: () async {
          if (reveal.value) { reveal.value = false; revealReason.value = null; return; }
          final reason = await requestDataRevealReason(context);
          if (reason != null && context.mounted) { revealReason.value = reason; reveal.value = true; }
        }, child: Text(reveal.value ? tr.hidePhone : tr.revealPhoneAudited)),
        IconButton(onPressed: () => context.go('/deliveries'), icon: const Icon(Icons.close)),
      ],
      child: AdminView(view: 'shipment', params: {'id': id, 'reveal': reveal.value, if (revealReason.value != null) 'reason': revealReason.value}, builder: (context, d, refresh) {
        final sh = Map<String, dynamic>.from(d['shipment']);
        return ListView(children: [
          Section(title: '${sh['method']} · ${sh['provider'] ?? sh['busCompany'] ?? sh['riderName'] ?? ''}', trailing: Pill('${sh['status']}', tone: toneFor(sh['status'])), child: Wrap(spacing: 16, runSpacing: 8, children: [
            if (sh['providerRef'] != null) Text(tr.courierRef('${sh['providerRef']}')),
            if (sh['riderPhone'] != null) Text(tr.riderRef('${sh['riderPhone']}', '${sh['riderRef']}')),
            if (sh['waybillNumber'] != null) Text(tr.waybill('${sh['waybillNumber']}', '${sh['originPark'] ?? ''}', '${sh['destinationPark']}')),
            if (sh['packingVideoKey'] != null) FileChip(k: sh['packingVideoKey'], label: tr.packingVideo),
            if (sh['meetupPlace'] != null) Text(tr.meetup('${sh['meetupPlace']['name']}', '${when(sh['meetupAt'])}')),
            Text(tr.deliveredConfirmed('${when(sh['deliveredAt'])}', '${when(sh['confirmedAt'])}')),
            TextButton(onPressed: () => context.go('/transactions/${sh['agreementId']}'), child: Text(tr.openTransaction)),
          ])),
          const SizedBox(height: 12),
          Section(title: tr.actions, child: Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(onPressed: () async { final n = await _text(context, tr.addANoteToTheProof); if (n != null && context.mounted && await runAdminAction(context, ref, 'delivery.note', {'shipmentId': id, 'note': n})) refresh(); }, child: Text(tr.addNote)),
            if (sh['method'] == 'BUS') OutlinedButton(onPressed: () async { final n = await _text(context, tr.whoAtTheParkOfficeConfirmed); if (n != null && context.mounted && await runAdminAction(context, ref, 'delivery.parkConfirm', {'shipmentId': id, 'officeName': n})) refresh(); }, child: Text(tr.parkOfficeConfirmedArrival)),
          ])),
          const SizedBox(height: 12),
          ProofChain(events: List.from(d['events']), chain: d['chain']),
          const SizedBox(height: 24),
        ]);
      }),
    );
  }
}

Future<String?> _text(BuildContext context, String title) {
  final c = TextEditingController();
  return showDialog<String>(context: context, builder: (d) => AlertDialog(
        title: Text(title), content: SizedBox(width: 400, child: TextField(controller: c, autofocus: true, maxLines: 3)),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr.cancel)), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim().isEmpty ? null : c.text.trim()), child: Text(tr.save))],
      ));
}
