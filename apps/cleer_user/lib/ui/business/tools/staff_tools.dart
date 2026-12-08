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

String staffRoleName(String role) => role == 'SHIPPING' ? 'Shipping' : 'Products';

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
          Text('Shops you help with', style: pt(13, w: w6, c: PC.navy)),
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
                  TextButton(onPressed: () async { if (await _store(context, ref, 'staffRespond', {'id': s.id, 'accept': false}, 'Invite declined') != null) ref.invalidate(myStaffShopsProvider); }, child: const Text('Decline')),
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

/// Owner: invite people by phone with a role, and remove them.
class RealStaffScreen extends HookConsumerWidget {
  const RealStaffScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = useState(0);
    final team = useFuture(useMemoized(() => ref.read(storefrontRepositoryProvider).action('staffList'), [version.value]));
    final phone = useTextEditingController();
    final role = useState('LISTINGS');
    final busy = useState(false);
    useListenable(phone);
    final rows = (team.data?.getOrNull()?['staff'] as List? ?? const []).cast<Map>();
    final failed = team.connectionState == ConnectionState.waiting ? null : team.data?.exceptionOrNull() ?? team.error;
    final national = nigerianNational(phone.text);
    return PScreen(title: 'Staff', children: [
      const PNote(tone: PTone.grey, body: 'Staff help run your shop from their own Cleer account. They never see your bank details, release or refund money, or change your shop settings.'),
      PBox(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Your team · up to 5', style: pt(13, w: w6, c: PC.navy)),
          const SizedBox(height: 8),
          if (team.connectionState == ConnectionState.waiting && team.data == null) const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(color: AppColors.brandDeep))),
          // No storefront yet: say how to open one rather than "couldn't load".
          if (failed != null && (failed is NotFound || failureCode(failed) == 'NOT_FOUND')) const OpenStoreFirstNote()
          else if (failed != null) LoadFailedNote(error: failed, onRetry: () => version.value++),
          if (failed == null && team.data != null && rows.isEmpty) Text('No staff yet.', style: pt(13, c: PC.mute)),
          for (final m in rows)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${m['name']}', style: pt(14, w: w6, c: PC.navy)),
                    Text('${staffRoleName('${m['role']}')} · ${m['status'] == 'INVITED' ? 'invited' : 'active'}', style: pt(11, c: PC.slate)),
                  ]),
                ),
                // The owner moves someone to the other role; it applies on their next step.
                TextButton(
                  key: ValueKey('staffMove:${m['id']}'),
                  onPressed: () async {
                    final to = '${m['role']}' == 'SHIPPING' ? 'LISTINGS' : 'SHIPPING';
                    if (await _store(context, ref, 'staffSetRole', {'id': m['id'], 'role': to}, tr.staffRoleChanged) != null) version.value++;
                  },
                  child: Text(tr.staffMoveToRole(staffRoleName('${m['role']}' == 'SHIPPING' ? 'LISTINGS' : 'SHIPPING'))),
                ),
                TextButton(
                  key: ValueKey('staffRemove:${m['id']}'),
                  style: TextButton.styleFrom(foregroundColor: PC.red),
                  onPressed: () async {
                    if (!await _confirm(context, tr.staffRemoveMemberTitle('${m['name']}'), tr.staffRemoveMemberBody, tr.remove) || !context.mounted) return;
                    if (await _store(context, ref, 'staffRemove', {'id': m['id']}, tr.staffRemovedFromTeam) != null) version.value++;
                  },
                  child: Text(tr.remove),
                ),
              ]),
            ),
        ]),
      ),
      PBox(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Add someone', style: pt(13, w: w6, c: PC.navy)),
          const SizedBox(height: 8),
          TextField(controller: phone, keyboardType: TextInputType.phone, inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')), LengthLimitingTextInputFormatter(18)],
              decoration: InputDecoration(hintText: 'Their Cleer phone number, e.g. 0803…', errorText: national == null && phone.text.replaceAll(RegExp(r'\D'), '').length >= 11 ? tr.phoneNumberNotValid : null)),
          const SizedBox(height: 10),
          PPills(labels: const ['Products', 'Shipping'], index: role.value == 'SHIPPING' ? 1 : 0, onPick: (i) => role.value = i == 1 ? 'SHIPPING' : 'LISTINGS'),
          const SizedBox(height: 6),
          Text(role.value == 'SHIPPING' ? 'Ships paid shop orders: books couriers, adds tracking and hands over.' : 'Adds and edits products and their stock, and answers buyer questions.', style: pt(12, c: PC.slate, h: 1.4)),
          const SizedBox(height: 12),
          PBtn('Send invite', expand: false, kind: PBtnKind.mint, onTap: busy.value || national == null ? null : () async {
            busy.value = true;
            final ok = await _store(context, ref, 'staffInvite', {'phone': '0$national', 'role': role.value}, 'Invite sent. They accept from Business tools.');
            busy.value = false;
            if (ok != null) { phone.clear(); version.value++; }
          }),
        ]),
      ),
    ]);
  }
}

/// Staff: the shop they help with, limited to their role.
class StaffShopScreen extends HookConsumerWidget {
  const StaffShopScreen({super.key, required this.shop});
  final StaffShop shop;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = useState(0);
    final shipping = shop.role == 'SHIPPING';
    final data = useFuture(useMemoized(() => ref.read(storefrontRepositoryProvider).action(shipping ? 'staffOrders' : 'staffShop', {'asStoreId': shop.storefrontId}), [version.value]));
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

    if (shipping) {
      final orders = (m?['orders'] as List? ?? const []).cast<Map>();
      return PScreen(title: shop.shopName, children: [
        PNote(tone: PTone.grey, body: 'Paid orders to ship for ${shop.shopName}. Payment and refunds stay with the owner.'),
        if (data.connectionState == ConnectionState.waiting && m == null) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (failed != null) LoadFailedNote(error: failed, onRetry: () => version.value++),
        if (failed == null && m != null && orders.isEmpty) Text('Nothing to ship right now.', style: pt(13, c: PC.mute)),
        for (final o in orders)
          PBox(
            padding: const EdgeInsets.all(14),
            child: InkWell(
              // Staff can't read the deal, so the delivery page is given the order line and buyer from this list.
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => DeliveryScreen(agreementId: '${o['id']}', asStaff: true, staffOrder: (code: '${o['code']}', item: '${o['item']}', buyer: '${o['buyer']}'))))
                  .then((_) { if (context.mounted) version.value++; }),
              child: Row(children: [
                const PhosphorIcon(PhosphorIconsFill.package, size: 22, color: PC.navy),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${o['item']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(14, w: w6, c: PC.navy)),
                    Text('#${o['code']} · for ${o['buyer']} · ${o['shipped'] == true ? 'on its way' : 'to ship'}', style: pt(11, c: PC.slate)),
                  ]),
                ),
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: PC.mute),
              ]),
            ),
          ),
        leave,
      ]);
    }

    final listings = [for (final l in (m?['listings'] as List? ?? const [])) StoreListing.fromJson(Map<String, dynamic>.from(l as Map))];
    return PScreen(title: shop.shopName, children: [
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
              // Products staff can take an item off the shop, as the owner can.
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
