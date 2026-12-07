import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/statements/statement_screens.dart' show naira;
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// How a bundle reads on a shop page: what's inside, how many can still be bought, and the saving.
class BundleView {
  const BundleView({required this.includes, required this.stock, required this.worth});
  final String includes;
  /// Bundles that can still be bought (null: no item tracks stock). 0 when any item is missing or off sale.
  final int? stock;
  final double worth;

  static BundleView? of(StoreListing b, List<StoreListing> all) {
    if (!b.isBundle) return null;
    final byId = {for (final l in all) l.id: l};
    var worth = 0.0;
    int? stock;
    final names = <String>[];
    for (final part in b.bundleItems) {
      final l = byId[part.listingId];
      if (l == null || !l.active) return BundleView(includes: names.join(' · '), stock: 0, worth: worth);
      worth += l.price * part.quantity;
      names.add(part.quantity > 1 ? '${l.title} ×${part.quantity}' : l.title);
      if (l.stock != null) {
        final can = l.stock! ~/ part.quantity;
        stock = stock == null ? can : (can < stock ? can : stock);
      }
    }
    return BundleView(includes: names.join(' · '), stock: stock, worth: worth);
  }
}

/// A bundle listing with the stock a buyer can actually get, so the normal card shows "Sold out" correctly.
StoreListing withBundleStock(StoreListing b, BundleView v) => StoreListing(
      id: b.id, title: b.title, price: b.price, category: b.category, description: b.description, photoKeys: b.photoKeys,
      stock: v.stock, deliveryMethods: b.deliveryMethods, active: b.active, soldCount: b.soldCount, collection: b.collection, tag: b.tag,
      bundleItems: b.bundleItems,
    );

/// Seller: pick 2–5 products and a price below their total.
class BundleEditorSheet extends HookConsumerWidget {
  const BundleEditorSheet({super.key, required this.listings, this.onSaved});
  final List<StoreListing> listings;
  final VoidCallback? onSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eligible = listings.where((l) => l.active && l.category == 'physical_goods' && !l.isBundle && l.bookingStartsAt == null && l.preOrderDeliveryDate == null).toList();
    final picked = useState<Map<String, int>>({});
    final name = useTextEditingController();
    final price = useTextEditingController();
    final saving = useState(false);
    useListenable(price);
    final total = eligible.fold<double>(0, (sum, l) => sum + l.price * (picked.value[l.id] ?? 0));
    final p = double.tryParse(price.text.replaceAll(',', '')) ?? 0;
    final count = picked.value.length;
    final valid = count >= 2 && count <= 5 && name.text.trim().isNotEmpty && p >= 100 && p < total;

    Future<void> save() async {
      saving.value = true;
      final r = await ref.read(storefrontRepositoryProvider).action('upsertBundle', {
        'title': name.text.trim(),
        'price': p,
        'items': [for (final e in picked.value.entries) {'listingId': e.key, 'quantity': e.value}],
      });
      saving.value = false;
      if (!context.mounted) return;
      r.fold((_) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.bundleSaved)));
        onSaved?.call();
        Navigator.of(context).maybePop();
      }, (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))));
    }

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.bundleEditorTitle, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
          const Gap(4),
          Text(tr.bundleEditorHelp, style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey600)),
          const Gap(12),
          if (eligible.length < 2) Text(tr.bundleNoItems)
          else ...[
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final l in eligible)
                  Row(children: [
                    Checkbox(
                      value: picked.value.containsKey(l.id),
                      onChanged: (on) => picked.value = on == true ? {...picked.value, l.id: 1} : ({...picked.value}..remove(l.id)),
                    ),
                    Expanded(child: Text('${l.title} · ${naira(l.price)}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (picked.value.containsKey(l.id)) ...[
                      IconButton(onPressed: picked.value[l.id]! > 1 ? () => picked.value = {...picked.value, l.id: picked.value[l.id]! - 1} : null, icon: const Icon(Icons.remove, size: 18)),
                      Text('${picked.value[l.id]}'),
                      IconButton(onPressed: picked.value[l.id]! < 10 ? () => picked.value = {...picked.value, l.id: picked.value[l.id]! + 1} : null, icon: const Icon(Icons.add, size: 18)),
                    ],
                  ]),
              ]),
            ),
            const Gap(8),
            TextField(controller: name, maxLength: 120, decoration: InputDecoration(labelText: tr.bundleName, counterText: ''), onChanged: (_) => picked.value = {...picked.value}),
            const Gap(8),
            TextField(controller: price, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(labelText: tr.bundlePrice)),
            const Gap(8),
            Text(count < 2 || count > 5 ? tr.bundleNeedItems : tr.bundleTotal(naira(total)), style: const TextStyle(fontSize: 12, color: AppColors.grey600)),
            if (count >= 2 && p > 0)
              Text(p < total ? tr.bundleSaving(naira(total - p)) : tr.bundlePriceTooHigh,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p < total ? AppColors.success : AppColors.error)),
            const Gap(12),
            KitPrimaryButton(label: tr.bundleSaveButton, navy: true, onPressed: valid && !saving.value ? save : null),
          ],
        ]),
      ),
    );
  }
}
