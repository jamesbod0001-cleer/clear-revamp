import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Results of the one search box in the side menu: deals by code, customers by name or phone, stores by name.
/// Sections the reader's role may not see come back empty from the server and are not shown.
class SearchPage extends ConsumerWidget {
  const SearchPage({super.key, required this.query});
  final String query;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: 'Search',
      actions: [SizedBox(width: 280, child: TextField(
        key: const Key('search-page-box'),
        controller: TextEditingController(text: query),
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Code, customer, phone or store', border: OutlineInputBorder()),
        onSubmitted: (v) => context.go('/search?q=${Uri.encodeQueryComponent(v.trim())}'),
      ))],
      subtitle: query.isEmpty ? 'Type a deal code, a customer’s name or phone, or a store’s name in the search box.' : 'Results for “$query”',
      child: query.trim().length < 2
          ? const KitEmpty('Type at least 2 characters.', icon: Icons.search, good: false)
          : AdminView(view: 'search', params: {'q': query.trim()}, builder: (context, d, _) {
              final deals = [for (final r in d['deals'] as List? ?? []) Map<String, dynamic>.from(r)];
              final customers = d['customers'] == null ? null : [for (final r in d['customers'] as List) Map<String, dynamic>.from(r)];
              final stores = d['stores'] == null ? null : [for (final r in d['stores'] as List) Map<String, dynamic>.from(r)];
              final openPerson = s != null && (s.can('risk.manage') || s.can('account.actions'));
              return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                KitTile(title: 'Transactions', icon: Icons.swap_horiz, child: KitTable(
                  columns: const ['Code', 'Amount', 'Status', 'Made'], flex: const [3, 2, 2, 2], empty: 'No deal code matches.',
                  rows: [for (final r in deals) KitTableRow([KitTable.cell('${r['code']}', strong: true), KitTable.cell(naira(r['amount'])),
                    Pill('${r['status']}'.replaceAll('_', ' ').toLowerCase(), tone: toneFor(r['status'])), KitTable.cell(when(r['createdAt'] as String?), muted: true)],
                    onTap: () => context.go('/transactions/${r['id']}'))])),
                if (customers != null) ...[
                  const SizedBox(height: 12),
                  KitTile(title: 'Customers', icon: Icons.people_outline, child: KitTable(
                    columns: const ['Name', 'Phone', 'ID level'], flex: const [3, 3, 2], empty: 'No customer matches.',
                    rows: [for (final r in customers) KitTableRow([KitTable.cell('${r['name']}', strong: true), KitTable.cell('${r['phone'] ?? '—'}'), KitTable.cell('${r['tier']}')],
                      onTap: () => context.go('/customers/${r['id']}'))])),
                ],
                if (stores != null) ...[
                  const SizedBox(height: 12),
                  KitTile(title: 'Stores', icon: Icons.storefront_outlined, child: KitTable(
                    columns: const ['Store', 'Address', 'Status'], flex: const [3, 3, 2], empty: 'No store matches.',
                    rows: [for (final r in stores) KitTableRow([KitTable.cell('${r['name']}', strong: true), KitTable.cell('/${r['handle']}'), Pill('${r['status']}', tone: toneFor(r['status']))],
                      onTap: openPerson ? () => context.go('/risk/user/${r['ownerId']}') : () => context.go('/stores'))])),
                ],
              ]);
            }),
    );
  }
}
