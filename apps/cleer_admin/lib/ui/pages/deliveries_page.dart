import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _cols = ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'ISSUE'];

/// Live deliveries by status, filterable by method. Stale = no event for 24h.
class DeliveriesPage extends HookWidget {
  const DeliveriesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final method = useState('ALL');
    return PageScaffold(
      title: 'Deliveries',
      actions: [SegmentedButton<String>(segments: const [ButtonSegment(value: 'ALL', label: Text('All')), ButtonSegment(value: 'COURIER', label: Text('Courier')), ButtonSegment(value: 'RIDER', label: Text('Rider')), ButtonSegment(value: 'BUS', label: Text('Bus')), ButtonSegment(value: 'MEETUP', label: Text('Meetup'))], selected: {method.value}, onSelectionChanged: (s) => method.value = s.first)],
      child: ViewBuilder(view: 'deliveries', builder: (context, d, refresh) {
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
                      title: Text(switch (s['method']) { 'BUS' => '${s['busCompany']} · ${s['waybillNumber']} → ${s['destinationPark']}', 'RIDER' => '${s['riderName']} · ${s['riderPhone']}', 'COURIER' => '${s['provider']}', _ => 'Meetup' }),
                      subtitle: Text('Last update ${when(last)}'),
                      trailing: Wrap(spacing: 6, children: [
                        if (s['method'] == 'BUS' && s['hasPackingVideo'] != true) const Pill('No packing video'),
                        if (stale) const Pill('No update 24h', tone: PillTone.bad),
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
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: 'Delivery',
      actions: [
        if (s?.can('pii.reveal') == true) TextButton(onPressed: () => reveal.value = !reveal.value, child: Text(reveal.value ? 'Hide phone' : 'Reveal phone (audited)')),
        IconButton(onPressed: () => context.go('/deliveries'), icon: const Icon(Icons.close)),
      ],
      child: ViewBuilder(view: 'shipment', params: {'id': id, 'reveal': reveal.value}, builder: (context, d, refresh) {
        final sh = Map<String, dynamic>.from(d['shipment']);
        return ListView(children: [
          Section(title: '${sh['method']} · ${sh['provider'] ?? sh['busCompany'] ?? sh['riderName'] ?? ''}', trailing: Pill('${sh['status']}', tone: toneFor(sh['status'])), child: Wrap(spacing: 16, runSpacing: 8, children: [
            if (sh['providerRef'] != null) Text('Courier ref ${sh['providerRef']}'),
            if (sh['riderPhone'] != null) Text('Rider ${sh['riderPhone']} · ref ${sh['riderRef']}'),
            if (sh['waybillNumber'] != null) Text('Waybill ${sh['waybillNumber']} · ${sh['originPark'] ?? ''} → ${sh['destinationPark']}'),
            if (sh['packingVideoKey'] != null) FileChip(k: sh['packingVideoKey'], label: 'Packing video'),
            if (sh['meetupPlace'] != null) Text('Meetup ${sh['meetupPlace']['name']} · ${when(sh['meetupAt'])}'),
            Text('Delivered ${when(sh['deliveredAt'])} · confirmed ${when(sh['confirmedAt'])}'),
            TextButton(onPressed: () => context.go('/transactions/${sh['agreementId']}'), child: const Text('Open transaction')),
          ])),
          const SizedBox(height: 12),
          Section(title: 'Actions', child: Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(onPressed: () async { final n = await _text(context, 'Add a note to the proof chain'); if (n != null && context.mounted && await runAdminAction(context, ref, 'delivery.note', {'shipmentId': id, 'note': n})) refresh(); }, child: const Text('Add note')),
            if (sh['method'] == 'BUS') OutlinedButton(onPressed: () async { final n = await _text(context, 'Who at the park office confirmed arrival?'); if (n != null && context.mounted && await runAdminAction(context, ref, 'delivery.parkConfirm', {'shipmentId': id, 'officeName': n})) refresh(); }, child: const Text('Park office confirmed arrival')),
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
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim().isEmpty ? null : c.text.trim()), child: const Text('Save'))],
      ));
}
