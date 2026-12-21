import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/bulk_select.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _gap = SizedBox(height: 12);
const _tiers = {'PHONE': 'Phone only', 'NIN': 'ID verified', 'BUSINESS': 'Business verified'};
const _statuses = {'ACTIVE': 'Active', 'FROZEN': 'Frozen', 'SUSPENDED': 'Suspended', 'PAUSED': 'Paused'};
PillTone _tierTone(Object? t) => t == 'NIN' || t == 'BUSINESS' ? PillTone.good : PillTone.warn;

/// Prototype "Identity integrity": accounts that share one phone and accounts still without a verified ID, with
/// decisions that can be applied to several at once. Names and numbers stay hidden until details are shown.
class IntegrityPage extends HookConsumerWidget {
  const IntegrityPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revealReason = useState<String?>(null);
    final revealed = revealReason.value != null;
    final chosenDevice = useState(<String>{});
    final chosenLegacy = useState(<String>{});
    final canFreeze = ref.watch(sessionProvider).value?.can('account.actions') == true;
    Future<void> toggleReveal() async {
      if (revealed) { revealReason.value = null; return; }
      final reason = await requestDataRevealReason(context);
      if (reason != null) revealReason.value = reason;
    }

    void openCustomer(Object? id) => context.go('/customers/${Uri.encodeComponent('$id')}');

    return PageScaffold(
      title: 'Identity integrity',
      subtitle: 'Accounts that may belong to one person, and accounts opened before ID was required. Choose several to decide them together; each one is still checked and logged.',
      actions: [OutlinedButton.icon(onPressed: toggleReveal, icon: Icon(revealed ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18), label: Text(revealed ? 'Hide details' : 'Show hidden details'))],
      child: AdminView(view: 'integrityCases', params: {'reveal': revealed, if (revealed) 'reason': revealReason.value}, builder: (context, d, refresh) {
        final devices = List<Map>.from(d['devices'] ?? const []);
        final legacy = Map<String, dynamic>.from(d['legacy'] ?? const {});
        final legacyRows = List<Map>.from(legacy['accounts'] ?? const []);
        final shared = devices.fold<int>(0, (n, c) => n + (c['accounts'] as List).length);
        final pickedDevice = stillListed(chosenDevice.value, [for (final c in devices) for (final a in c['accounts'] as List) '${a['id']}']);
        final pickedLegacy = stillListed(chosenLegacy.value, legacyRows.map((a) => '${a['id']}'));

        Widget accountRow(Map a, Set<String> picked, ValueNotifier<Set<String>> chosen, {bool selectable = true}) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                if (selectable)
                  BulkCheck(id: '${a['id']}', selected: picked.contains('${a['id']}'), full: picked.length >= bulkLimit, onChanged: () => chosen.value = toggleSelected(picked, '${a['id']}')),
                Expanded(flex: 4, child: KitTable.cell('${a['name'] ?? 'Customer'}', strong: true)),
                Expanded(flex: 3, child: KitTable.cell('${a['phone'] ?? '—'}', muted: true)),
                Expanded(flex: 3, child: Align(alignment: Alignment.centerLeft, child: Pill(_tiers['${a['tier']}'] ?? codeWords(a['tier']), tone: _tierTone(a['tier'])))),
                Expanded(flex: 2, child: KitTable.cell(_statuses['${a['status']}'] ?? codeWords(a['status']))),
                Expanded(flex: 3, child: KitTable.cell('Opened ${when(a['createdAt'])}', muted: true)),
                TextButton(onPressed: () => openCustomer(a['id']), child: Text(tr.integrityOpen)),
              ]),
            );

        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          KitRow(perRow: 4, children: [
            KitStat(label: 'Phones with several accounts', value: '${devices.length}', hint: '$shared accounts on them', icon: Icons.phonelink_lock_outlined, tone: devices.isEmpty ? PillTone.neutral : PillTone.warn),
            KitStat(label: 'Without a verified ID', value: '${legacy['total'] ?? 0}', hint: 'Phone-only accounts', icon: Icons.badge_outlined, tone: (legacy['total'] ?? 0) == 0 ? PillTone.neutral : PillTone.warn),
            KitStat(label: 'Dormant 30 days+', value: '${legacy['dormant'] ?? 0}', hint: 'No deal in 30 days', icon: Icons.bedtime_outlined),
            KitStat(label: 'Already restricted', value: '${legacy['restricted'] ?? 0}', hint: 'Frozen or suspended', icon: Icons.lock_outline),
          ]),
          _gap,
          if (!revealed) ...[
            const KitBanner('Names and phone numbers are hidden. Choose “Show hidden details” and say why to see them. Every time details are shown, it is logged.', icon: Icons.visibility_off_outlined),
            _gap,
          ],
          KitTile(
            icon: Icons.phonelink_lock_outlined, tone: devices.isEmpty ? PillTone.neutral : PillTone.warn,
            title: 'Phones used by more than one account',
            help: 'Each group is the customer accounts whose last sign-in came from the same phone. Several accounts can mean a shared family phone, or one person with burner accounts. Open each account before freezing.',
            note: devices.isEmpty ? null : '${devices.length} phones',
            child: devices.isEmpty ? const KitEmpty('No phone is used by more than one account.') : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              BulkBar(count: pickedDevice.length, total: shared,
                  onToggleAll: () => chosenDevice.value = toggleAll(pickedDevice, [for (final c in devices) for (final a in c['accounts'] as List) '${a['id']}']),
                  actions: [
                    if (canFreeze)
                      FilledButton.tonal(onPressed: pickedDevice.isEmpty ? null : () async {
                        if (await runBulkIdentityAction(context, ref, 'user.freeze', pickedDevice, confirmText: 'Freeze ${pickedDevice.length} accounts and sign them out everywhere? Unfreezing later needs a second admin.')) { chosenDevice.value = {}; refresh(); }
                      }, child: Text(tr.integrityFreezeChosen(pickedDevice.length)))
                    else
                      Text(tr.integrityFreezingNeedsTheAccountActions, style: TextStyle(fontSize: 12.5, color: kitMuted)),
                  ]),
              for (final (i, c) in devices.indexed)
                Container(
                  margin: EdgeInsets.only(top: i == 0 ? 0 : 10),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  decoration: BoxDecoration(border: Border.all(color: kitLine), borderRadius: BorderRadius.circular(10)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(tr.integrityPhone(c['ref']), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: kitInk)),
                      Pill('${(c['accounts'] as List).length} accounts', tone: PillTone.warn),
                      if ((c['unverified'] ?? 0) > 0) Pill('${c['unverified']} without a verified ID', tone: PillTone.bad),
                      if ((c['frozen'] ?? 0) > 0) Pill('${c['frozen']} restricted'),
                    ]),
                    const SizedBox(height: 6),
                    for (final a in c['accounts'] as List) accountRow(a as Map, pickedDevice, chosenDevice, selectable: canFreeze),
                  ]),
                ),
            ]),
          ),
          _gap,
          KitTile(
            icon: Icons.history_outlined, tone: legacyRows.isEmpty ? PillTone.neutral : PillTone.warn,
            title: 'Accounts without a verified ID',
            help: 'Accounts opened before ID was required, or that never finished verifying. They can sign in, but where ID is required they cannot send, receive or accept money until they verify. Ask them to verify; each one gets a message in the app.',
            note: legacyRows.length < (legacy['total'] ?? 0) ? 'Oldest ${legacyRows.length} of ${legacy['total']}' : null,
            child: legacyRows.isEmpty ? const KitEmpty('Every account has a verified ID.') : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              BulkBar(count: pickedLegacy.length, total: legacyRows.length,
                  onToggleAll: () => chosenLegacy.value = toggleAll(pickedLegacy, legacyRows.map((a) => '${a['id']}').toList()),
                  actions: [
                    FilledButton.tonal(onPressed: pickedLegacy.isEmpty ? null : () async {
                      if (await runBulkIdentityAction(context, ref, 'identity.askReverify', pickedLegacy, confirmText: 'Ask ${pickedLegacy.length} customers to verify their ID? Each gets a message in the app.')) { chosenLegacy.value = {}; refresh(); }
                    }, child: Text(tr.integrityAskToVerifyId(pickedLegacy.length))),
                  ]),
              for (final a in legacyRows) accountRow(a, pickedLegacy, chosenLegacy),
            ]),
          ),
        ]);
      }),
    );
  }
}
