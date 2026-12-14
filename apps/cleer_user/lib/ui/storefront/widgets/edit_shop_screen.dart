import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/page_note.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/storefront/widgets/area_field.dart';
import 'package:cleer/ui/storefront/widgets/shop_avatar.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Sends a shop action; true when it was saved. The same shape as the shop screen's own.
typedef EditShopAct = Future<bool> Function(String action, Map<String, dynamic> payload, [String? ok]);

/// When the shop's name may next change: null when it may change now.
DateTime? shopNameLockedUntil(Storefront store, DateTime now) {
  final last = store.nameChangedAt;
  if (last == null) return null;
  final next = last.add(const Duration(days: CleerRules.shopNameChangeDays));
  return next.isAfter(now) ? next : null;
}

/// What changed on the Edit shop page, as the server's `update` takes it. Unchanged fields are left out, so saving
/// one thing never rewrites another.
Map<String, dynamic> shopChanges(Storefront store, {required String name, required String bio, required String city, required String hours, required String whatsapp, required String instagram, required String delivery, required String returns, String? logoKey, bool logoChanged = false, Object? pickupPlace}) {
  String was(String? v) => (v ?? '').trim();
  return {
    if (logoChanged) 'logo': logoKey == null ? null : {'key': logoKey},
    if (name.trim() != was(store.name)) 'name': name.trim(),
    if (bio.trim() != was(store.bio)) 'bio': bio.trim(),
    if (city.trim() != was(store.city)) 'city': city.trim(),
    if (hours.trim() != was(store.hours)) 'hours': hours.trim(),
    if (whatsapp.trim() != was(store.whatsapp)) 'whatsapp': whatsapp.trim(),
    if (instagram.trim() != was(store.instagram)) 'instagram': instagram.trim(),
    if (delivery.trim() != was(store.deliveryInfo)) 'deliveryInfo': delivery.trim(),
    if (returns.trim() != was(store.returnsInfo)) 'returnsInfo': returns.trim(),
    // Only sent when the seller filled it in, so saving other details never wipes a saved pickup address.
    if (pickupPlace != null) 'pickupPlace': pickupPlace,
  };
}

/// Edit shop: the picture, the name and everything buyers read about the shop, on one page.
class EditShopScreen extends HookConsumerWidget {
  const EditShopScreen({super.key, required this.store, required this.act, this.pickPicture, this.resolvePicture, this.now});

  /// Where the picture is read from; left out, the app's storage.
  final Future<Uri?> Function(String key)? resolvePicture;
  final Storefront store;
  final EditShopAct act;

  /// Chooses and uploads a picture, giving its storage key. Left out, the camera or gallery is offered.
  final Future<String?> Function()? pickPicture;
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = useTextEditingController(text: store.name);
    final bio = useTextEditingController(text: store.bio);
    final city = useTextEditingController(text: store.city);
    final delivery = useTextEditingController(text: store.deliveryInfo);
    final returns = useTextEditingController(text: store.returnsInfo);
    final hours = useTextEditingController(text: store.hours);
    final whatsapp = useTextEditingController(text: store.whatsapp);
    final instagram = useTextEditingController(text: store.instagram);
    final pickupKey = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final logo = useState(store.logoKey);
    final busy = useState(false);
    final uploading = useState(false);
    final lockedUntil = shopNameLockedUntil(store, now ?? DateTime.now());

    Future<void> choosePicture() async {
      if (uploading.value) return;
      uploading.value = true;
      try {
        final key = pickPicture != null
            ? await pickPicture!()
            : (await pickAndUploadPhotos(context, ref, scope: 'logo', max: 1, folder: 'storefronts'))?.firstOrNull;
        if (key != null) logo.value = key;
      } catch (_) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.shopPictureFailed)));
      } finally {
        uploading.value = false;
      }
    }

    Widget label(String text) => Padding(padding: const EdgeInsets.only(top: 20, bottom: 12), child: Text(text, style: context.typo.titleSmall));

    return Scaffold(
      appBar: AppBar(title: Text(tr.editShopTitle), actions: const [PageNoteHelpButton(id: 'edit-shop')]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            PageNote(id: 'edit-shop', text: tr.noteEditShop),
            KitCard(
              child: Row(children: [
                ShopAvatar(name: name.text.isEmpty ? store.name : name.text, logoKey: logo.value, size: 72, onEdit: choosePicture, resolve: resolvePicture),
                const Gap(16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr.shopPictureTitle, style: context.typo.titleSmall),
                    const Gap(2),
                    Text(tr.shopPictureHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                    const Gap(6),
                    Wrap(spacing: 4, children: [
                      TextButton.icon(
                        key: const Key('shop-picture-choose'),
                        onPressed: uploading.value ? null : choosePicture,
                        icon: uploading.value ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.brandDeep)) : PhosphorIcon(PhosphorIconsBold.camera, size: 16),
                        label: Text(logo.value == null ? tr.shopPictureAdd : tr.shopPictureChange),
                      ),
                      if (logo.value != null) TextButton(key: const Key('shop-picture-remove'), onPressed: () => logo.value = null, child: Text(tr.shopPictureRemove)),
                    ]),
                  ]),
                ),
              ]),
            ),
            label(tr.editShopAboutSection),
            TextField(
              key: const Key('shop-name'),
              controller: name,
              readOnly: lockedUntil != null,
              maxLength: 40,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: tr.storeName,
                counterText: '',
                helperMaxLines: 2,
                helperText: lockedUntil != null ? tr.shopNameWait(DateFormat('d MMMM').format(lockedUntil)) : tr.shopNameHelp(CleerRules.shopNameChangeDays),
              ),
            ),
            const Gap(8),
            TextField(key: const Key('shop-bio'), controller: bio, maxLines: 3, maxLength: 500, decoration: InputDecoration(labelText: tr.aboutYourStore)),
            AreaField(key: const Key('shop-city'), controller: city, label: tr.editShopArea, helper: tr.editShopAreaHelp),
            const Gap(8),
            TextField(key: const Key('shop-hours'), controller: hours, maxLength: 140, decoration: InputDecoration(labelText: tr.storeHours, hintText: tr.storeHoursHint, counterText: '')),
            label(tr.editShopReachSection),
            TextField(key: const Key('shop-whatsapp'), controller: whatsapp, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.storeWhatsappNumber, helperText: tr.storeWhatsappHelp)),
            const Gap(8),
            TextField(key: const Key('shop-instagram'), controller: instagram, maxLength: 60, autocorrect: false, decoration: InputDecoration(labelText: tr.shopInstagram, hintText: tr.shopInstagramHint, prefixText: '@', counterText: '')),
            label(tr.editShopDeliverySection),
            TextField(key: const Key('shop-delivery'), controller: delivery, maxLength: 140, decoration: InputDecoration(labelText: tr.delivery, hintText: tr.storeDeliveryHint, counterText: '')),
            const Gap(8),
            TextField(key: const Key('shop-returns'), controller: returns, maxLength: 140, decoration: InputDecoration(labelText: tr.storeReturns, hintText: tr.storeReturnsHint, counterText: '')),
            label(tr.shopPickupTitle),
            Text(store.courierReady ? tr.shopPickupSaved : tr.shopPickupHelp, style: context.typo.bodySmall),
            const Gap(8),
            DeliveryAddressForm(key: pickupKey, nameLabel: tr.shopPickupName, initialName: store.name),
            const Gap(16),
            KitNote(text: tr.shopLinkFixed(store.url.replaceFirst('https://', '')), icon: PhosphorIconsBold.link),
            const Gap(16),
            KitPrimaryButton(
              key: const Key('shop-save'),
              label: tr.save,
              busy: busy.value,
              onPressed: uploading.value
                  ? null
                  : () async {
                      final changes = shopChanges(store,
                          name: name.text, bio: bio.text, city: city.text, hours: hours.text, whatsapp: whatsapp.text,
                          instagram: instagram.text.replaceFirst(RegExp(r'^@'), ''), delivery: delivery.text, returns: returns.text,
                          logoKey: logo.value, logoChanged: logo.value != store.logoKey, pickupPlace: pickupKey.currentState?.place);
                      if (changes.isEmpty) return Navigator.pop(context);
                      busy.value = true;
                      final ok = await act('update', changes, tr.saved);
                      if (!context.mounted) return;
                      busy.value = false;
                      if (ok) Navigator.pop(context);
                    },
            ),
          ]),
        ),
      ),
    );
  }
}

/// Opens Edit shop as its own page.
Future<void> openEditShop(BuildContext context, Storefront store, EditShopAct act) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => EditShopScreen(store: store, act: act)));
