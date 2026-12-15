import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer/ui/business/tools/open_store_first.dart';
import 'package:cleer_core/cleer_core.dart' show NotFound;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:cleer/ui/storefront/widgets/listing_questions.dart';
import 'package:cleer/ui/storefront/widgets/my_storefront_screen.dart' show ListingEditorSheet;
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart' show storeShelves;
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef StaffShop = ({String id, String storefrontId, String shopName, String role, String status});

/// A role's name for the person on the team (Biz-Staff).
String staffRoleName(String role) => role == 'SHIPPING' ? tr.teamWhoPacker : tr.teamWhoManager;

Future<Map<String, dynamic>?> _store(BuildContext context, WidgetRef ref, String action, [Map<String, dynamic> p = const {}, String? ok]) async {
  final r = await ref.read(storefrontRepositoryProvider).action(action, p);
  if (!context.mounted) return null;
  return r.fold((m) {
    if (ok != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
    return m;
  }, (e) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
    return null;
  });
}

/// Asks before a step that can't be undone from here. True when the person confirms.
Future<bool> _confirm(BuildContext context, String title, String body, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr.cancel)),
          TextButton(onPressed: () => Navigator.pop(d, true), style: TextButton.styleFrom(foregroundColor: PC.red), child: Text(yes)),
        ],
      ),
    ) ==
    true;

/// The ten-digit national part of a Nigerian number typed or pasted as 0803…, 803…, 234803…, +234 803… or +2340803….
String? nigerianNational(String input) {
  var d = input.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('234') && d.length > 10) d = d.substring(3);
  if (d.startsWith('0')) d = d.substring(1);
  return d.length == 10 ? d : null;
}

/// A list that could not be loaded says so and offers another go. It is never shown as an empty list.
class LoadFailedNote extends StatelessWidget {
  const LoadFailedNote({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        PNote(tone: PTone.red, title: tr.toolLoadFailed, body: failureText(error)),
        const SizedBox(height: 8),
        PBtn(tr.tryAgain, expand: false, height: 40, size: 13, kind: PBtnKind.outline, onTap: onRetry),
      ]);
}

/// Shops the signed-in person helps with, including invites waiting for an answer.
final myStaffShopsProvider = FutureProvider.autoDispose<List<StaffShop>>((ref) async {
  final r = await ref.watch(storefrontRepositoryProvider).action('myStaffShops');
  return [
    for (final s in (r.getOrThrow()['shops'] as List? ?? const []))
      (id: '${s['id']}', storefrontId: '${s['storefrontId']}', shopName: '${s['shopName']}', role: '${s['role']}', status: '${s['status']}'),
  ];
});

/// Business tools hub card: invites to accept and shops to open. Hidden when there are none.
class StaffShopsCard extends ConsumerWidget {
  const StaffShopsCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(myStaffShopsProvider);
    if (loaded.hasError && !loaded.isLoading) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: PBox(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr.staffShopsLoadFailed, style: pt(13, c: PC.slate, h: 1.4)),
            const SizedBox(height: 8),
            PBtn(tr.tryAgain, expand: false, height: 36, size: 13, kind: PBtnKind.outline, onTap: () => ref.invalidate(myStaffShopsProvider)),
          ]),
        ),
      );
    }
    final shops = loaded.value ?? const [];
    if (shops.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: PBox(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.shopsYouHelpWith, style: pt(13, w: w6, c: PC.navy)),
          for (final s in shops)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.shopName, style: pt(14, w: w6, c: PC.navy)),
                    Text('${staffRoleName(s.role)}${s.status == 'INVITED' ? ' · invite' : ''}', style: pt(11, c: PC.slate)),
                  ]),
                ),
                if (s.status == 'INVITED') ...[
                  TextButton(onPressed: () async { if (await _store(context, ref, 'staffRespond', {'id': s.id, 'accept': false}, 'Invite declined') != null) ref.invalidate(myStaffShopsProvider); }, child: Text(tr.decline)),
                  PBtn('Accept', expand: false, height: 36, size: 13, kind: PBtnKind.mint, onTap: () async {
                    if (await _store(context, ref, 'staffRespond', {'id': s.id, 'accept': true}, 'You’re on the team') != null) ref.invalidate(myStaffShopsProvider);
                  }),
                ] else
                  PBtn('Open', expand: false, height: 36, size: 13, kind: PBtnKind.outline,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StaffShopScreen(shop: s)))),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// The board's names for the stored roles (Biz-Staff): LISTINGS is a Manager, SHIPPING a Packer.
String staffRoleLine(String role) => role == 'SHIPPING' ? tr.teamPackerRole : tr.teamManagerRole;

String _initials(String name) {
  // Words only: "Tolu Adebayo (you)" is TA, not T(.
  final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty && RegExp(r'^[^\W\d_]', unicode: true).hasMatch(w)).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

/// One person on the team: initials, name and what they can do.
class _TeamRow extends StatelessWidget {
  const _TeamRow({super.key, required this.name, required this.line, this.onTap});
  final String name, line;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            PAvatar(_initials(name)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: pt(14, w: w6, c: PC.navy)),
                const SizedBox(height: 2),
                Text(line, style: pt(12, c: PC.slate)),
              ]),
            ),
            if (onTap != null) const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: PC.mute),
          ]),
        ),
      );
}

/// Owner: the team (Biz-Staff). Each person's role, what each role can do, and the way to invite someone.
class RealStaffScreen extends HookConsumerWidget {
  const RealStaffScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = useState(0);
    final team = useFuture(useMemoized(() => ref.read(storefrontRepositoryProvider).action('staffList'), [version.value]));
    final m = team.data?.getOrNull();
    final rows = (m?['staff'] as List? ?? const []).cast<Map>();
    final failed = team.connectionState == ConnectionState.waiting ? null : team.data?.exceptionOrNull() ?? team.error;
    final noShop = failed != null && (failed is NotFound || failureCode(failed) == 'NOT_FOUND');
    final max = (m?['max'] as num?)?.toInt();
    final full = max != null && rows.length >= max;

    Future<void> manage(Map member) async {
      final name = '${member['name']}';
      final manager = '${member['role']}' != 'SHIPPING';
      final picked = await showModalBottomSheet<String>(
        context: context,
        builder: (sheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text(name, style: pt(15, w: w6, c: PC.navy)), subtitle: Text(staffRoleLine('${member['role']}'))),
            ListTile(
              key: ValueKey('staffMove:${member['id']}'),
              leading: const PhosphorIcon(PhosphorIconsBold.userSwitch, size: 18, color: PC.navy),
              title: Text(manager ? tr.teamMakePacker : tr.teamMakeManager),
              onTap: () => Navigator.pop(sheet, 'move'),
            ),
            ListTile(
              key: ValueKey('staffRemove:${member['id']}'),
              leading: const PhosphorIcon(PhosphorIconsBold.userMinus, size: 18, color: PC.red),
              title: Text(tr.teamRemoveFromTeam, style: pt(14, c: PC.red)),
              onTap: () => Navigator.pop(sheet, 'remove'),
            ),
          ]),
        ),
      );
      if (!context.mounted || picked == null) return;
      if (picked == 'move') {
        if (await _store(context, ref, 'staffSetRole', {'id': member['id'], 'role': manager ? 'PACKER' : 'MANAGER'}, tr.staffRoleChanged) != null) version.value++;
      } else if (picked == 'remove') {
        if (!await _confirm(context, tr.staffRemoveMemberTitle(name), tr.staffRemoveMemberBody, tr.remove) || !context.mounted) return;
        if (await _store(context, ref, 'staffRemove', {'id': member['id']}, tr.staffRemovedFromTeam) != null) version.value++;
      }
    }

    Widget perm(String what, String who) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(child: Text(what, style: pt(13, c: PC.ink))),
            Text(who, style: pt(13, w: w6, c: who == tr.teamWhoOwner ? PC.slate : PC.navy)),
          ]),
        );

    return PScreen(
      noteId: 'team',
      note: tr.noteTeam,
      title: tr.teamTitle,
      footer: noShop || failed != null && m == null
          ? null
          : [
              PBtn(tr.teamInviteButton, icon: PhosphorIconsBold.userPlus, kind: PBtnKind.mint, onTap: m == null || full ? null : () async {
                final sent = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(builder: (_) => const StaffInviteScreen()));
                if (sent == true) version.value++;
              }),
            ],
      children: [
        if (team.connectionState == ConnectionState.waiting && m == null)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        // No storefront yet: say how to open one rather than "couldn't load".
        if (noShop) const OpenStoreFirstNote()
        else if (failed != null) LoadFailedNote(error: failed, onRetry: () => version.value++),
        if (m != null) ...[
          PList(rows: [
            _TeamRow(name: tr.teamOwnerYou('${(m['owner'] as Map?)?['name'] ?? ''}'.trim()), line: tr.teamOwnerRole),
            for (final member in rows)
              _TeamRow(
                key: ValueKey('staffRow:${member['id']}'),
                name: '${member['name']}',
                line: member['status'] == 'INVITED' ? tr.teamInvitedRole(staffRoleLine('${member['role']}')) : staffRoleLine('${member['role']}'),
                onTap: () => manage(member),
              ),
          ]),
          if (full) PNote(tone: PTone.amber, body: tr.teamFull(max ?? 0)),
          PBox(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr.teamWhatEachRole, style: pt(13, w: w6, c: PC.navy)),
              const SizedBox(height: 6),
              perm(tr.teamPermProducts, tr.teamWhoManager),
              perm(tr.teamPermSent, tr.teamWhoBoth),
              perm(tr.teamPermChat, tr.teamWhoManager),
              perm(tr.teamPermPayouts, tr.teamWhoOwner),
              perm(tr.teamPermMoney, tr.teamWhoOwner),
            ]),
          ),
          PNote(tone: PTone.grey, icon: PhosphorIconsBold.info, body: tr.teamRemoveNote),
        ],
      ],
    );
  }
}

/// Owner: invite someone by name and phone (Staff-Invite). The switches decide their role: orders make a Manager,
/// marking items as sent alone makes a Packer. Payouts and bank details are never offered (owner only).
class StaffInviteScreen extends HookConsumerWidget {
  const StaffInviteScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = useTextEditingController();
    final phone = useTextEditingController();
    final orders = useState(true);
    final sent = useState(true);
    final busy = useState(false);
    useListenable(name);
    useListenable(phone);
    final national = nigerianNational(phone.text);
    final role = orders.value ? 'MANAGER' : sent.value ? 'PACKER' : null;
    final ready = name.text.trim().isNotEmpty && national != null && role != null && !busy.value;

    Widget toggle(String key, String title, String sub, bool on, ValueChanged<bool> set) => InkWell(
          key: ValueKey(key),
          onTap: () => set(!on),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: pt(14, w: w6, c: PC.navy)),
                  const SizedBox(height: 2),
                  Text(sub, style: pt(12, c: PC.slate)),
                ]),
              ),
              Semantics(toggled: on, child: PToggle(on)),
            ]),
          ),
        );

    return PScreen(
      title: tr.teamInviteButton,
      footer: [
        PBtn(tr.teamInviteSend, kind: PBtnKind.mint, spin: busy.value, onTap: !ready ? null : () async {
          busy.value = true;
          final ok = await _store(context, ref, 'staffInvite', {'name': name.text.trim(), 'phone': '0$national', 'role': role}, tr.teamInviteSentToast);
          busy.value = false;
          if (ok != null && context.mounted) Navigator.of(context).maybePop(true);
        }),
      ],
      children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.teamInviteName, style: pt(13, w: w6, c: PC.navy)),
          const SizedBox(height: 6),
          TextField(key: const ValueKey('inviteName'), controller: name, textCapitalization: TextCapitalization.words, inputFormatters: [LengthLimitingTextInputFormatter(60)]),
          const SizedBox(height: 14),
          Text(tr.teamInvitePhone, style: pt(13, w: w6, c: PC.navy)),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('invitePhone'),
            controller: phone,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')), LengthLimitingTextInputFormatter(18)],
            decoration: InputDecoration(errorText: national == null && phone.text.replaceAll(RegExp(r'\D'), '').length >= 11 ? tr.phoneNumberNotValid : null),
          ),
        ]),
        Text(tr.teamInviteWhat, style: pt(15, w: w7, c: PC.navy)),
        // Orders include marking them as sent, so turning orders on turns that on, and turning that off turns orders off.
        PList(rows: [
          toggle('inviteOrders', tr.teamInviteOrders, tr.teamInviteOrdersSub, orders.value, (v) { orders.value = v; if (v) sent.value = true; }),
          toggle('inviteSent', tr.teamInviteSent, tr.teamInviteSentSub, sent.value, (v) { sent.value = v; if (!v) orders.value = false; }),
        ]),
        Text(role == 'MANAGER' ? tr.teamInviteAsManager : role == 'PACKER' ? tr.teamInviteAsPacker : tr.teamInvitePickOne, style: pt(12, c: PC.slate, h: 1.4)),
        PNote(tone: PTone.grey, icon: PhosphorIconsBold.lockSimple, body: tr.teamInviteNote),
      ],
    );
  }
}

/// The shop's orders for its team. Packers get paid orders to send; Managers also get ones to accept, and the chat.
class _StaffOrders extends HookConsumerWidget {
  const _StaffOrders({required this.shop, required this.manager});
  final StaffShop shop;
  final bool manager;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = useState(0);
    final data = useFuture(useMemoized(() => ref.read(storefrontRepositoryProvider).action('staffOrders', {'asStoreId': shop.storefrontId}), [version.value]));
    final m = data.data?.getOrNull();
    final failed = data.connectionState == ConnectionState.waiting ? null : data.data?.exceptionOrNull() ?? data.error;
    final orders = (m?['orders'] as List? ?? const []).cast<Map>();
    String state(Map o) => switch ('${o['status']}') {
          'AWAITING_RECIPIENT' => o['canAccept'] == true ? tr.staffOrderToAccept : tr.staffOrderOwnerAccepts,
          'AWAITING_FUNDING' => tr.staffOrderWaitingPay,
          _ => o['shipped'] == true ? tr.staffOrderOnWay : tr.staffOrderToShip,
        };
    final toSend = (Map o) => const {'FUNDED', 'IN_PROGRESS'}.contains('${o['status']}');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (data.connectionState == ConnectionState.waiting && m == null) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.brandDeep))),
      if (failed != null) LoadFailedNote(error: failed, onRetry: () => version.value++),
      if (failed == null && m != null && orders.isEmpty) Text(tr.nothingToShipRightNow, style: pt(13, c: PC.mute)),
      for (final o in orders)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: PBox(
            key: ValueKey('staffOrder:${o['id']}'),
            padding: const EdgeInsets.all(14),
            // Staff can't read the deal, so the delivery page is given the order line and buyer from this list.
            onTap: !toSend(o) ? null : () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => DeliveryScreen(agreementId: '${o['id']}', asStaff: true, staffOrder: (code: '${o['code']}', item: '${o['item']}', buyer: '${o['buyer']}'))))
                .then((_) { if (context.mounted) version.value++; }),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const PhosphorIcon(PhosphorIconsFill.package, size: 22, color: PC.navy),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${o['item']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(14, w: w6, c: PC.navy)),
                    Text(tr.staffOrderStatusLine('${o['code']}', '${o['buyer']}', state(o)), style: pt(11, c: PC.slate)),
                  ]),
                ),
                if (toSend(o)) const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: PC.mute),
              ]),
              if (manager) ...[
                const SizedBox(height: 10),
                Row(children: [
                  if (o['canAccept'] == true) ...[
                    // Flexible: a button's label shrinks inside a row rather than asking for unlimited width.
                    Flexible(
                      child: PBtn(tr.staffOrderAccept, key: ValueKey('staffAccept:${o['id']}'), expand: false, height: 36, size: 13, kind: PBtnKind.mint, onTap: () async {
                        if (await _store(context, ref, 'staffAcceptOrder', {'asStoreId': shop.storefrontId, 'agreementId': o['id']}, tr.staffOrderAccepted) != null) { version.value++; dealTouched('${o['id']}'); }
                      }),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: PBtn(tr.staffOrderMessage, key: ValueKey('staffChat:${o['id']}'), icon: PhosphorIconsBold.chatText, expand: false, height: 36, size: 13, kind: PBtnKind.outline,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StaffChatScreen(shop: shop, agreementId: '${o['id']}', code: '${o['code']}')))),
                  ),
                ]),
              ],
            ]),
          ),
        ),
    ]);
  }
}

/// A Manager answers the buyer as the shop. Numbers in the buyer's messages are hidden; replies carry their first name.
class StaffChatScreen extends HookConsumerWidget {
  const StaffChatScreen({super.key, required this.shop, required this.agreementId, required this.code});
  final StaffShop shop;
  final String agreementId, code;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = useState(0);
    final text = useTextEditingController();
    final busy = useState(false);
    useListenable(text);
    final data = useFuture(useMemoized(() => ref.read(storefrontRepositoryProvider).action('staffChat', {'asStoreId': shop.storefrontId, 'agreementId': agreementId}), [version.value]));
    final m = data.data?.getOrNull();
    final failed = data.connectionState == ConnectionState.waiting ? null : data.data?.exceptionOrNull() ?? data.error;
    final messages = (m?['messages'] as List? ?? const []).cast<Map>();
    String who(String from) => from == 'SHOP' ? tr.staffChatShop : from == 'BUYER' ? tr.staffChatBuyer : tr.staffChatCleer;
    return PScreen(
      title: tr.staffChatTitle(code),
      footer: [
        Expanded(
          child: TextField(
            key: const ValueKey('staffChatInput'),
            controller: text,
            minLines: 1,
            maxLines: 4,
            inputFormatters: [LengthLimitingTextInputFormatter(1000)],
            decoration: InputDecoration(hintText: tr.staffChatHint),
          ),
        ),
        SizedBox(width: 110, child: PBtn(tr.staffChatSend, key: const ValueKey('staffChatSend'), icon: PhosphorIconsBold.paperPlaneTilt, expand: false, kind: PBtnKind.mint, spin: busy.value,
            onTap: busy.value || text.text.trim().isEmpty ? null : () async {
              busy.value = true;
              final ok = await _store(context, ref, 'staffChatSend', {'asStoreId': shop.storefrontId, 'agreementId': agreementId, 'body': text.text.trim()});
              busy.value = false;
              if (ok != null) { text.clear(); version.value++; }
            })),
      ],
      children: [
        PNote(tone: PTone.grey, icon: PhosphorIconsBold.shieldCheck, body: tr.staffChatNote),
        if (data.connectionState == ConnectionState.waiting && m == null) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (failed != null) LoadFailedNote(error: failed, onRetry: () => version.value++),
        if (failed == null && m != null && messages.isEmpty) Text(tr.staffChatEmpty, style: pt(13, c: PC.mute)),
        for (final msg in messages)
          Align(
            alignment: msg['from'] == 'SHOP' ? Alignment.centerRight : Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: PBox(
                color: msg['from'] == 'SHOP' ? PC.greenBg : msg['from'] == 'CLEER' ? PC.amberBg : Colors.white,
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(who('${msg['from']}'), style: pt(11, w: w6, c: PC.slate)),
                  const SizedBox(height: 4),
                  Text('${msg['body']}', style: pt(14, c: PC.ink, h: 1.4)),
                ]),
              ),
            ),
          ),
      ],
    );
  }
}

/// Staff: the shop they help with, limited to their role. A Manager gets products, questions and orders; a Packer
/// gets the orders to send.
class StaffShopScreen extends HookConsumerWidget {
  const StaffShopScreen({super.key, required this.shop});
  final StaffShop shop;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = useState(0);
    final packer = shop.role == 'SHIPPING';
    // Both roles may read the shop's public details; only a Manager's screen uses them.
    final data = useFuture(useMemoized(() => ref.read(storefrontRepositoryProvider).action('staffShop', {'asStoreId': shop.storefrontId}), [version.value]));
    final m = data.data?.getOrNull();
    final failed = data.connectionState == ConnectionState.waiting ? null : data.data?.exceptionOrNull() ?? data.error;
    Future<bool> save(Map<String, dynamic> p, String ok) async => await _store(context, ref, 'upsertListing', {...p, 'asStoreId': shop.storefrontId}, ok) != null && (version.value++ >= 0);
    // Staff can leave a team themselves; the owner is told.
    final leave = Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Center(
        child: TextButton(
          key: const ValueKey('staffLeave'),
          style: TextButton.styleFrom(foregroundColor: PC.red),
          onPressed: () async {
            if (!await _confirm(context, tr.staffLeaveTitle(shop.shopName), tr.staffLeaveBody, tr.staffLeaveConfirm) || !context.mounted) return;
            if (await _store(context, ref, 'staffLeave', {'id': shop.id}, tr.staffLeftTeam) == null || !context.mounted) return;
            ref.invalidate(myStaffShopsProvider);
            Navigator.of(context).maybePop();
          },
          child: Text(tr.staffLeaveTeam),
        ),
      ),
    );

    if (packer) {
      return PScreen(title: shop.shopName, children: [
        PNote(tone: PTone.grey, body: 'Paid orders to ship for ${shop.shopName}. Payment and refunds stay with the owner.'),
        _StaffOrders(shop: shop, manager: false),
        leave,
      ]);
    }

    final listings = [for (final l in (m?['listings'] as List? ?? const [])) StoreListing.fromJson(Map<String, dynamic>.from(l as Map))];
    return PScreen(title: shop.shopName, children: [
      Text(tr.staffOrdersTitle, style: pt(15, w: w7, c: PC.navy)),
      _StaffOrders(shop: shop, manager: true),
      // Not expanded: the screen is a scrolling list, where an Expanded button breaks the layout.
      PBtn('Add product', icon: PhosphorIconsBold.plus, kind: PBtnKind.mint, expand: false, onTap: () => CustomBottomSheet.show(context: context, child: ListingEditorSheet(shelves: storeShelves(listings), onSave: (p) => save(p, 'Product added')))),
      PBox(padding: const EdgeInsets.all(14), child: SellerQuestionsList(asStoreId: shop.storefrontId)),
      if (data.connectionState == ConnectionState.waiting && m == null) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.brandDeep))),
      if (failed != null) LoadFailedNote(error: failed, onRetry: () => version.value++),
      for (final l in listings.where((l) => l.active && !l.isBundle))
        PBox(
          padding: const EdgeInsets.all(14),
          child: InkWell(
            onTap: () => CustomBottomSheet.show(context: context, child: ListingEditorSheet(listing: l, shelves: storeShelves(listings), onSave: (p) => save(p, 'Product saved'))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.title, style: pt(14, w: w6, c: PC.navy)),
                  Text('${naira(l.price)}${l.stock == null ? '' : ' · ${l.stock} left'}', style: pt(11, c: PC.slate)),
                ]),
              ),
              const PhosphorIcon(PhosphorIconsBold.pencilSimple, size: 16, color: PC.mute),
              // A Manager can take an item off the shop, as the owner can.
              IconButton(
                key: ValueKey('staffRemoveListing:${l.id}'),
                tooltip: tr.staffRemoveProductHint,
                icon: const PhosphorIcon(PhosphorIconsBold.trash, size: 16, color: PC.red),
                onPressed: () async {
                  if (!await _confirm(context, tr.storeRemoveItemTitle, tr.storeRemoveItemBody(l.title), tr.remove) || !context.mounted) return;
                  if (await _store(context, ref, 'deleteListing', {'id': l.id, 'asStoreId': shop.storefrontId}, tr.removed) != null) version.value++;
                },
              ),
            ]),
          ),
        ),
      leave,
    ]);
  }
}
