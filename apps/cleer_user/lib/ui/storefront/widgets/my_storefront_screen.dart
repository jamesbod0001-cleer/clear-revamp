import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:share_plus/share_plus.dart';

/// Route: StorefrontRoute (/profile/storefront). Gated: NIN + 5 completed + trust ≥ 60 + no lost disputes.
class MyStorefrontScreen extends HookConsumerWidget {
  const MyStorefrontScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elig = ref.watch(storefrontEligibilityProvider);
    final store = ref.watch(myStorefrontProvider);
    Future<void> act(String a, Map<String, dynamic> p, [String? ok]) async {
      final r = await ref.read(storefrontRepositoryProvider).action(a, p);
      r.fold((_) { ref.invalidate(myStorefrontProvider); if (ok != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok))); },
          (f) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(f)))); });
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(title: const Text('My storefront'), backgroundColor: const Color(0xFFF6F7F9), actions: [
        if (store.value != null) IconButton(tooltip: 'Badge', icon: PhosphorIcon(PhosphorIcons.sealCheck()), onPressed: () => SellerBadgeRoute().push(context)),
        if (store.value != null) IconButton(tooltip: 'Share', icon: PhosphorIcon(PhosphorIcons.shareNetwork()), onPressed: () => SharePlus.instance.share(ShareParams(text: 'Shop with me safely on Cleer — your money is protected until delivery: ${store.value!.url}'))),
      ]),
      body: store.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(failureText(e))),
        data: (s) {
          if (s == null) {
            return elig.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(failureText(e))),
              data: (e) => e.eligible ? _CreateStore(onCreate: (p) => act('create', p, 'Your storefront is live')) : _Locked(e: e),
            );
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 100), children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(20)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(s.name, style: context.typo.titleLarge.copyWith(color: context.color.white))),
                  if (s.isRegisteredBusiness) Chip(label: const Text('Registered business'), avatar: PhosphorIcon(PhosphorIcons.buildings(PhosphorIconsStyle.fill), size: 16)),
                ]),
                Text(s.url.replaceFirst('https://', ''), style: context.typo.bodySmall.copyWith(color: context.color.white)),
                const Gap(8),
                Text('${s.views} views · ${s.listings.length} listings · ${s.isLive ? 'Live' : s.status == 'SUSPENDED' ? 'Suspended' : 'Paused'}', style: context.typo.bodySmall.copyWith(color: context.color.white)),
                const Gap(12),
                Row(children: [
                  FilledButton.tonal(onPressed: () => Clipboard.setData(ClipboardData(text: s.url)), child: const Text('Copy link')),
                  const Gap(8),
                  if (s.status != 'SUSPENDED') TextButton(style: TextButton.styleFrom(foregroundColor: context.color.white), onPressed: () => act('setStatus', {'status': s.isLive ? 'PAUSED' : 'LIVE'}, s.isLive ? 'Paused' : 'Live again'), child: Text(s.isLive ? 'Pause' : 'Go live')),
                  TextButton(style: TextButton.styleFrom(foregroundColor: context.color.white), onPressed: () => PublicStorefrontRoute(handle: s.handle).push(context), child: const Text('Preview')),
                ]),
              ]),
            ),
            const Gap(20),
            Text('Listings', style: context.typo.titleMedium),
            const Gap(8),
            if (s.listings.isEmpty) Text('Add your first product or service. Buyers pay into escrow from your link.', style: context.typo.bodySmall),
            for (final l in s.listings)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: context.color.outline)),
                child: ListTile(
                  leading: l.photoKeys.isEmpty ? const Icon(Icons.image_outlined) : SizedBox(width: 56, child: ProofThumbs(keys: [l.photoKeys.first])),
                  title: Text(l.title), subtitle: Text('${naira(l.price)} · ${l.soldCount} sold${l.stock != null ? ' · ${l.stock} left' : ''}'),
                  trailing: PopupMenuButton<String>(onSelected: (v) => v == 'edit'
                      ? CustomBottomSheet.show(context: context, child: ListingEditorSheet(listing: l, onSave: (p) => act('upsertListing', p, 'Saved')))
                      : act('deleteListing', {'id': l.id}, 'Removed'),
                    itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('Edit')), PopupMenuItem(value: 'delete', child: Text('Remove'))]),
                ),
              ),
          ]);
        },
      ),
      floatingActionButton: store.value == null ? null : FloatingActionButton.extended(
        onPressed: () => CustomBottomSheet.show(context: context, child: ListingEditorSheet(onSave: (p) => act('upsertListing', p, 'Listing added'))),
        icon: const Icon(Icons.add), label: const Text('Add listing'),
      ),
    );
  }
}

class _Locked extends StatelessWidget {
  const _Locked({required this.e});
  final StorefrontEligibility e;
  @override
  Widget build(BuildContext context) {
    Widget row(bool ok, String t, String d, VoidCallback? go) => ListTile(
          leading: PhosphorIcon(ok ? PhosphorIcons.checkCircle(PhosphorIconsStyle.fill) : PhosphorIcons.circle(), color: ok ? context.color.primary : context.color.grey800),
          title: Text(t), subtitle: Text(d), trailing: !ok && go != null ? const Icon(Icons.chevron_right) : null, onTap: ok ? null : go);
    return ListView(padding: const EdgeInsets.all(16), children: [
      PhosphorIcon(PhosphorIcons.storefront(PhosphorIconsStyle.duotone), size: 48, color: context.color.secondary),
      const Gap(12),
      Text('Unlock your storefront', style: context.typo.headlineSmall),
      const Gap(6),
      Text('Storefronts are for trusted sellers, so buyers know you’re real.', style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
      const Gap(16),
      Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: context.color.outline)),
        child: Column(children: [
          row(e.ninVerified, 'NIN verified', 'Confirms who you are', () => VerifyIdentityRoute().push(context)),
          row(e.completedCount >= 5, '5 completed transactions', '${e.completedCount} of 5', () => CreateAgreementRoute(type: AgreementType.request).push(context)),
          row(e.trustScore >= 60, 'Trust score 60+', 'Now ${e.trustScore}', null),
          row(e.lostDisputes == 0, 'No lost disputes', e.lostDisputes == 0 ? 'Clean record' : '${e.lostDisputes} lost', null),
        ]),
      ),
    ]);
  }
}

class _CreateStore extends HookWidget {
  const _CreateStore({required this.onCreate});
  final Future<void> Function(Map<String, dynamic>) onCreate;
  @override
  Widget build(BuildContext context) {
    final name = useTextEditingController();
    final handle = useTextEditingController();
    final city = useTextEditingController();
    final bio = useTextEditingController();
    final busy = useState(false);
    useListenable(name); useListenable(handle);
    final valid = RegExp(r'^[a-z0-9](?:[a-z0-9-]{1,22}[a-z0-9])$').hasMatch(handle.text);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('You’re eligible', style: context.typo.headlineSmall),
      const Gap(12),
      TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Store name')),
      const Gap(8),
      TextField(controller: handle, inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-z0-9-]')), LengthLimitingTextInputFormatter(24)], decoration: InputDecoration(labelText: 'Link', prefixText: 'cleer.ng/s/', errorText: handle.text.isNotEmpty && !valid ? '3–24 lowercase letters, numbers or dashes' : null)),
      const Gap(8),
      TextField(controller: city, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'City')),
      const Gap(8),
      TextField(controller: bio, maxLines: 3, decoration: const InputDecoration(labelText: 'About your store')),
      const Gap(16),
      FilledButton(onPressed: name.text.trim().isNotEmpty && valid && !busy.value ? () async { busy.value = true; await onCreate({'name': name.text.trim(), 'handle': handle.text, 'city': city.text.trim(), 'bio': bio.text.trim()}); busy.value = false; } : null, child: const Text('Create storefront')),
    ]);
  }
}

class ListingEditorSheet extends HookConsumerWidget {
  const ListingEditorSheet({super.key, this.listing, required this.onSave});
  final StoreListing? listing;
  final Future<void> Function(Map<String, dynamic>) onSave;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = useTextEditingController(text: listing?.title);
    final price = useTextEditingController(text: listing?.price.toStringAsFixed(0));
    final desc = useTextEditingController(text: listing?.description);
    final stock = useTextEditingController(text: listing?.stock?.toString());
    final category = useState(listing?.category ?? 'physical_goods');
    final methods = useState<Set<String>>({...?listing?.deliveryMethods, if (listing == null) ...['COURIER', 'MEETUP']});
    final photos = useState<List<String>>(listing?.photoKeys ?? []);
    final busy = useState(false);
    useListenable(title); useListenable(price);
    final p = double.tryParse(price.text) ?? 0;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(listing == null ? 'New listing' : 'Edit listing', style: context.typo.titleLarge),
      const Gap(12),
      TextField(controller: title, decoration: const InputDecoration(labelText: 'Title')),
      const Gap(8),
      Row(children: [
        Expanded(child: TextField(controller: price, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Price', prefixText: '₦'))),
        const Gap(8),
        Expanded(child: TextField(controller: stock, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Stock (optional)'))),
      ]),
      const Gap(8),
      TextField(controller: desc, maxLines: 2, decoration: const InputDecoration(labelText: 'Description')),
      const Gap(8),
      SegmentedButton<String>(segments: const [ButtonSegment(value: 'physical_goods', label: Text('Product')), ButtonSegment(value: 'service_work', label: Text('Service'))], selected: {category.value}, onSelectionChanged: (s) => category.value = s.first),
      if (category.value == 'physical_goods') ...[
        const Gap(8),
        Wrap(spacing: 6, children: [for (final m in const [('COURIER', 'Courier'), ('RIDER', 'Rider'), ('BUS', 'Bus'), ('MEETUP', 'Meetup')])
          FilterChip(label: Text(m.$2), selected: methods.value.contains(m.$1), onSelected: (v) { final n = {...methods.value}; v ? n.add(m.$1) : n.remove(m.$1); methods.value = n; })]),
      ],
      const Gap(8),
      OutlinedButton.icon(onPressed: () async { final k = await pickAndUploadPhotos(context, ref, scope: 'listing'); if (k != null) photos.value = [...photos.value, ...k]; }, icon: const Icon(Icons.add_a_photo_outlined), label: Text(photos.value.isEmpty ? 'Add photos' : '${photos.value.length} photo(s)')),
      const Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(
        onPressed: title.text.trim().isNotEmpty && p >= 100 && !busy.value ? () async {
          busy.value = true;
          await onSave({if (listing != null) 'id': listing!.id, 'title': title.text.trim(), 'price': p, 'description': desc.text.trim(), 'category': category.value,
            'stock': int.tryParse(stock.text), 'deliveryMethods': methods.value.toList(), 'photos': [for (final k in photos.value) {'key': k}]});
          if (context.mounted) Navigator.pop(context);
        } : null,
        child: const Text('Save'),
      )),
      const Gap(12),
    ]);
  }
}
