import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

String _status(Object? s) => switch ('$s') { 'LIVE' => 'Live', 'PAUSED' => 'Paused', 'SUSPENDED' => 'Suspended', 'DRAFT' => 'Not live yet', _ => '$s' };

/// Every seller's store: status, seller, listings, views and paid orders. Suspend and restore use the same actions as
/// the customer's account page, with a reason saved to the audit log.
class StoresPage extends HookConsumerWidget {
  const StoresPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = useState<String?>(null);
    final search = useTextEditingController();
    final q = useState('');
    final s = ref.watch(sessionProvider).value;
    final mayAct = s?.can('account.actions') == true && s?.previewing != true;
    return PageScaffold(
      title: 'Sellers & stores',
      subtitle: 'Each seller’s shop, how it is doing, and suspend or restore it.',
      actions: [
        SizedBox(width: 240, child: TextField(
          controller: search,
          decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Store name or address', border: OutlineInputBorder()),
          onSubmitted: (v) => q.value = v.trim(),
        )),
      ],
      child: AdminView(view: 'stores', params: {if (status.value != null) 'status': status.value, if (q.value.isNotEmpty) 'q': q.value}, builder: (context, d, refresh) {
        final summary = Map<String, dynamic>.from(d['summary'] ?? {});
        final stores = [for (final r in d['stores'] as List? ?? []) Map<String, dynamic>.from(r)];
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          Align(alignment: Alignment.centerLeft, child: KitSwitch<String?>(
            options: const {null: 'All', 'LIVE': 'Live', 'PAUSED': 'Paused', 'SUSPENDED': 'Suspended', 'DRAFT': 'Not live yet'},
            counts: {for (final e in summary.entries) e.key: (e.value as num).toInt()},
            value: status.value, onChanged: (v) => status.value = v,
          )),
          const SizedBox(height: 12),
          KitTile(
            title: 'Stores',
            icon: Icons.storefront_outlined,
            child: KitTable(
              columns: const ['Store', 'Seller', 'Status', 'Listings · views', 'Paid orders', ''],
              flex: const [3, 2, 2, 2, 2, 2],
              empty: 'No stores match.',
              rows: [
                for (final st in stores)
                  KitTableRow([
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      KitTable.cell('${st['name']}', strong: true, lines: 1),
                      KitTable.cell('/${st['handle']}${st['city'] == null ? '' : ' · ${st['city']}'}', muted: true, lines: 1),
                    ]),
                    KitTable.cell('${(st['seller'] as Map?)?['name'] ?? '—'}'),
                    Pill(_status(st['status']), tone: toneFor(st['status'])),
                    KitTable.cell('${st['listings']} · ${st['views']}'),
                    KitTable.cell('${st['orders']} · ${naira(st['salesValue'])}'),
                    if (!mayAct)
                      const SizedBox.shrink()
                    else if (st['status'] == 'SUSPENDED')
                      OutlinedButton(
                        onPressed: () async { if (await runAdminAction(context, ref, 'store.restore', {'userId': st['ownerId']}, sensitive: true, confirmText: tr.restoreStorefrontConfirm)) refresh(); },
                        child: Text(tr.storesRestore))
                    else
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                        onPressed: () async { if (await runAdminAction(context, ref, 'store.suspend', {'userId': st['ownerId']}, sensitive: true, confirmText: tr.suspendStorefrontConfirm)) refresh(); },
                        child: Text(tr.storesSuspend)),
                  ], onTap: s != null && (s.can('risk.manage') || s.can('account.actions')) ? () => context.go('/risk/user/${st['ownerId']}') : null),
              ],
            ),
          ),
        ]);
      }),
    );
  }
}
