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
    final pane = useState('stores');
    final s = ref.watch(sessionProvider).value;
    final mayAct = s?.can('account.actions') == true && s?.previewing != true;
    final paneSwitch = Align(alignment: Alignment.centerLeft, child: KitSwitch<String>(
      key: const Key('storePanes'),
      options: const {'stores': 'Stores', 'attention': 'Needs attention', 'boosts': 'Boosts', 'drops': 'Price drops', 'promos': 'Promo codes', 'qa': 'Q&A'},
      value: pane.value, onChanged: (v) => pane.value = v,
    ));
    if (pane.value != 'stores') {
      return PageScaffold(
        title: 'Sellers & stores',
        subtitle: 'Boosts, price drops and promo codes across every shop, and what needs a look first.',
        child: Column(children: [paneSwitch, const SizedBox(height: 12), Expanded(child: StoreOversight(pane: pane.value, mayAct: mayAct, canModerate: s?.can('support.reply') == true))]),
      );
    }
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
          paneSwitch,
          const SizedBox(height: 12),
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

String _until(Object? iso) => iso == null ? '—' : 'until ${when('$iso')}';

/// Oversight panes: live boosts, price drops and promo codes, with the controls that reach the seller's shop.
/// Nothing here moves money: a paused boost is not refunded, an ended drop or code only stops the lower price.
class StoreOversight extends ConsumerWidget {
  const StoreOversight({super.key, required this.pane, required this.mayAct, required this.canModerate});
  final String pane;
  final bool mayAct, canModerate;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AdminView(view: 'storeOversight', builder: (context, d, refresh) {
        final boosts = [for (final r in d['boosts'] as List? ?? []) Map<String, dynamic>.from(r)];
        final drops = [for (final r in d['drops'] as List? ?? []) Map<String, dynamic>.from(r)];
        final promos = [for (final r in d['promos'] as List? ?? []) Map<String, dynamic>.from(r)];
        final flags = [for (final r in d['flags'] as List? ?? []) Map<String, dynamic>.from(r)];
        Future<void> run(String action, Map<String, dynamic> payload, String confirm) async {
          if (await runAdminAction(context, ref, action, payload, sensitive: true, confirmText: confirm)) refresh();
        }
        Widget dropActions(Map r) => !mayAct ? const SizedBox.shrink() : Wrap(spacing: 6, children: [
              OutlinedButton(onPressed: () => run('priceDrop.end', {'listingId': r['listingId'], 'warn': r['flag'] != null}, r['flag'] != null ? 'End this price drop and warn the seller?' : 'End this price drop? The regular price applies to new orders.'),
                  style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error), child: Text(r['flag'] != null ? 'End drop & warn' : 'End drop')),
              if (r['flag'] != null) OutlinedButton(onPressed: () => run('priceDrop.warn', {'listingId': r['listingId']}, 'Warn the seller and leave the drop on?'), child: const Text('Warn only')),
            ]);
        Widget promoAction(Map r) => !mayAct || r['live'] != true ? const SizedBox.shrink() : OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
              onPressed: () => run('promo.end', {'storefrontId': r['storefrontId']}, 'End ${r['code']} now? Checkout stops accepting it.'), child: const Text('End code'));
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: switch (pane) {
          'attention' => [
              KitTile(title: 'Needs attention', icon: Icons.flag_outlined, tone: flags.isEmpty ? PillTone.good : PillTone.bad,
                help: 'Price drops right after a price rise, and promo codes used far more than usual.',
                child: flags.isEmpty ? const KitEmpty('Nothing needs attention. New flags appear here as they happen.') : Column(children: [
                  for (final f in flags)
                    KitAction(title: '${f['title']}', text: '${f['detail']}', control: f['kind'] == 'DROP'
                        ? dropActions(drops.firstWhere((x) => x['listingId'] == f['listingId'], orElse: () => {...f, 'flag': f['detail']}))
                        : promoAction(promos.firstWhere((x) => x['storefrontId'] == f['storefrontId'], orElse: () => {'live': false}))),
                ])),
            ],
          'boosts' => [
              KitTile(title: 'Boosts', icon: Icons.rocket_launch_outlined, help: 'Products shown first as Sponsored. Pausing does not refund the seller or add days back.',
                child: KitTable(columns: const ['Product', 'Status', 'Ends', ''], flex: const [4, 2, 2, 2], empty: 'No live boosts.', rows: [
                  for (final b in boosts)
                    KitTableRow([
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [KitTable.cell('${b['listingTitle']}', strong: true, lines: 1), KitTable.cell('${b['storeName']} · ${naira(b['amount'])} paid', muted: true, lines: 1)]),
                      Pill(b['state'] == 'PAUSED' ? 'Paused by Cleer' : b['state'] == 'LIVE' ? 'Live' : 'Not showing', tone: b['state'] == 'LIVE' ? PillTone.good : PillTone.neutral),
                      KitTable.cell(_until(b['endsAt']), muted: true),
                      !mayAct ? const SizedBox.shrink() : b['state'] == 'PAUSED'
                          ? OutlinedButton(onPressed: () => run('boost.resume', {'id': b['id']}, 'Resume this boost until its original end?'), child: const Text('Resume'))
                          : OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                              onPressed: () => run('boost.pause', {'id': b['id']}, 'Pause this boost? It stops showing as Sponsored. The seller is not refunded.'), child: const Text('Pause boost')),
                    ]),
                ])),
            ],
          'drops' => [
              KitTile(title: 'Price drops', icon: Icons.timer_outlined, help: 'Live price drops. Ending one puts the regular price back for new orders.',
                child: KitTable(columns: const ['Product', 'Price', 'Ends', ''], flex: const [4, 3, 2, 3], empty: 'No live price drops.', rows: [
                  for (final r in drops)
                    KitTableRow([
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [KitTable.cell('${r['title']}', strong: true, lines: 1), KitTable.cell(r['flag'] ?? '${r['storeName']}', muted: true, lines: 2)]),
                      KitTable.cell('${naira(r['price'])} → ${naira(r['dropPrice'])}${r['percent'] == null ? '' : ' (−${r['percent']}%)'}'),
                      KitTable.cell(_until(r['endsAt']), muted: true),
                      dropActions(r),
                    ]),
                ])),
            ],
          'promos' => [
              KitTile(title: 'Promo codes', icon: Icons.confirmation_number_outlined, help: 'Each shop’s promo code and how often it is used. A busy code may have been shared on a coupon site.',
                child: KitTable(columns: const ['Code', 'Discount', 'Uses', ''], flex: const [4, 2, 3, 2], empty: 'No shop has a promo code.', rows: [
                  for (final r in promos)
                    KitTableRow([
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [KitTable.cell('${r['code']} · ${r['storeName']}', strong: true, lines: 1), if (r['flag'] != null) KitTable.cell('${r['flag']}', muted: true, lines: 2)]),
                      KitTable.cell('${r['percent']}% off'),
                      KitTable.cell(r['live'] == true ? '${r['uses']} · about ${r['usesPerDay']} a day' : '${r['uses']} · ended'),
                      promoAction(r),
                    ]),
                ])),
            ],
          _ => [
              KitTile(title: 'Questions on listings', icon: Icons.forum_outlined, help: 'Public questions buyers ask on products. Hide one that shares a phone number or asks to deal outside Cleer.',
                child: d['questions'] == null
                    ? const KitEmpty('Moderating questions needs the support reply permission.', icon: Icons.lock_outline, good: false)
                    : KitAction(title: '${d['questions']['total']} recent questions', text: '${d['questions']['unanswered']} waiting for the seller · ${d['questions']['hidden']} hidden',
                        button: 'Open moderation', onPressed: canModerate ? () => context.go('/support') : null)),
              const SizedBox(height: 8),
              const KitBanner('In Support, choose “Listing questions” to hide or restore a question.', tone: PillTone.info),
            ],
        });
      });
}
