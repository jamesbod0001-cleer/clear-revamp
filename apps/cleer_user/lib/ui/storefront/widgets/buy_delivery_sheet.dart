import 'package:cleer/ui/delivery/widgets/parcel_sizes.dart';
import 'package:cleer/ui/storefront/find/find_area_store.dart';
import 'package:cleer/ui/delivery/widgets/delivery_chip.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/legacy.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer_core/cleer_core.dart' show Agreement;
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:cleer/ui/delivery/widgets/mark_as_shipped_view.dart' show CourierQuoteTile;
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What the buyer chose before paying: a courier price to add to the payment, or to arrange delivery with the seller.
class BuyDeliveryChoice {
  const BuyDeliveryChoice.courier(CourierQuote this.quote);
  const BuyDeliveryChoice.arrange() : quote = null;
  final CourierQuote? quote;
}

/// Shown before a shop purchase is created: the buyer enters where it is going, sees live courier prices, and sees
/// the whole payment (item, delivery, payment fee, total) before committing. Returns null if they back out.
class BuyDeliverySheet extends HookConsumerWidget {
  const BuyDeliverySheet({super.key, this.listing, this.agreementId, this.shortCode, this.linkId, this.recipientPhone, this.quantity = 1, required this.itemTotal, this.buyerName, this.buyerPhone, this.dropoff, this.feeBearer})
      : assert(listing != null || agreementId != null || shortCode != null || linkId != null || recipientPhone != null);
  /// A payment link with courier delivery: priced before the deal is made.
  final String? linkId;
  /// Send funds: priced from the saved pickup address of the person being paid, for a parcel size the buyer picks.
  final String? recipientPhone;
  /// A deal a seller sent that the buyer has not accepted yet: priced by its link code.
  final String? shortCode;
  /// Before a deal exists the price is asked for the listing; afterwards for the deal itself.
  final StoreListing? listing;
  final String? agreementId;
  final int quantity;
  final double itemTotal;
  final String? buyerName, buyerPhone;
  /// The address the buyer already gave while making the deal: prices are for it, and it is not asked for again.
  final Map<String, dynamic>? dropoff;
  /// Who pays the payment fee on the deal being made, so the total shown is the one the buyer will pay.
  final String? feeBearer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courier = useState(true);
    final form = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final quotes = useState<List<CourierQuote>?>(null);
    final picked = useState<CourierQuote?>(null);
    final busy = useState(false);
    final error = useState<String?>(null);
    final ready = useState(dropoff != null);
    final size = useState('S');
    final parcel = parcelSizes.firstWhere((s) => s.$1 == size.value);
    // The address this buyer last had something delivered to, offered with one tap.
    final lastAddress = useFuture(useMemoized(() => dropoff != null
        ? Future<Map<String, dynamic>?>.value(null)
        : ref.read(deliveryRepositoryProvider).action('mine', 'myDropoff').then((r) => (r.getOrNull()?['dropoff'] as Map?)?.cast<String, dynamic>()).catchError((_) => null)));

    // The state the buyer last searched in on Find a product, to start the State box with. They can change it.
    final searchState = useFuture(useMemoized(() => dropoff != null ? Future<String?>.value(null) : ref.read(findAreaStoreProvider).load().then((a) => stateInArea(a)).catchError((_) => null)));
    useEffect(() {
      if (searchState.data != null) WidgetsBinding.instance.addPostFrameCallback((_) => form.currentState?.suggestState(searchState.data!));
      return null;
    }, [searchState.data]);

    Future<void> seePrices() async {
      final place = dropoff ?? form.currentState?.place;
      if (place == null) {
        error.value = tr.deliveryFillAddress;
        return;
      }
      busy.value = true;
      error.value = null;
      final r = recipientPhone != null
          ? await ref.read(deliveryRepositoryProvider).action('-', 'prequote', {
              'recipientPhone': recipientPhone, 'itemNgn': itemTotal, 'weightKg': parcel.$2,
              'dimensions': {'length': parcel.$3[0], 'width': parcel.$3[1], 'height': parcel.$3[2]}, 'dropoff': place,
            })
          : linkId != null
          ? await ref.read(deliveryRepositoryProvider).action('-', 'prequote', {'linkId': linkId, 'dropoff': place})
          : shortCode != null
          ? await ref.read(deliveryRepositoryProvider).action('-', 'prequote', {'shortCode': shortCode, 'dropoff': place})
          : agreementId != null
          ? await ref.read(deliveryRepositoryProvider).action(agreementId!, 'prequote', {'dropoff': place})
          // No deal exists yet, so the price is asked for the listing itself.
          : await ref.read(deliveryRepositoryProvider).action('-', 'prequote', {'listingId': listing!.id, 'quantity': quantity, 'dropoff': place});
      if (!context.mounted) return;
      busy.value = false;
      r.fold((m) {
        final list = ((m['quotes'] as List?) ?? []).map((q) => CourierQuote.fromJson(Map<String, dynamic>.from(q))).toList()
          ..sort((a, b) => a.total.compareTo(b.total));
        quotes.value = list;
        picked.value = list.firstOrNull;
        if (list.isEmpty) error.value = tr.deliveryNoCourier;
      }, (f) => error.value = failureText(f));
    }

    final q = courier.value ? picked.value : null;
    final list = quotes.value ?? const <CourierQuote>[];
    return SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.deliveryHowTitle, style: context.typo.titleLarge),
        const Gap(12),
        KitChips(children: [
          DlvChip(label: tr.deliveryByCourier, selected: courier.value, onTap: busy.value ? null : () => courier.value = true),
          DlvChip(label: dropoff != null ? tr.createCourierLetSeller : tr.deliveryArrange, selected: !courier.value, onTap: busy.value ? null : () => courier.value = false),
        ]),
        const Gap(12),
        // Kept in the tree while hidden so an address already typed is not lost when switching back.
        Offstage(
          offstage: !courier.value,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (dropoff != null) Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(tr.sdcDeliveringTo([dropoff!['address'], dropoff!['state']].where((x) => x != null && '$x'.isNotEmpty).join(', ')), style: context.typo.titleSmall),
            ) else ...[
              if (lastAddress.data != null)
                Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                  key: const ValueKey('useLastAddress'),
                  // One tap: the address goes in and its courier prices are asked for at once.
                  onPressed: busy.value ? null : () {
                    form.currentState?.fill(lastAddress.data!);
                    if (form.currentState?.place != null) seePrices();
                  },
                  icon: const Icon(Icons.history, size: 18),
                  label: Text(tr.useLastAddress),
                )),
              if (lastAddress.data != null) const Gap(10),
              DeliveryAddressForm(
              key: form,
              initialName: buyerName,
              initialPhone: buyerPhone,
              enabled: !busy.value,
              onChanged: () {
                ready.value = form.currentState?.place != null;
                // A price belongs to one address: changing it means asking again.
                if (quotes.value != null) {
                  quotes.value = null;
                  picked.value = null;
                }
              },
            ),
            ],
            if (recipientPhone != null) ...[
              // The buyer does not have the item, so they pick the closest size; the seller confirms it on accepting.
              KitLabel(tr.parcelSizeTitle),
              KitChips(children: [
                for (final (k, label) in [for (final s in parcelSizes) (s.$1, parcelSizeLabel(s.$1))])
                  DlvChip(label: label, selected: size.value == k, onTap: busy.value ? null : () { size.value = k; quotes.value = null; picked.value = null; }),
              ]),
              Padding(padding: const EdgeInsets.only(top: 6, bottom: 8), child: Text(tr.parcelSizeHelp, style: context.typo.bodySmall)),
            ],
            if (list.isNotEmpty) ...[
              const Gap(6),
              KitLabel(tr.deliveryPickCourier),
              for (final o in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: CourierQuoteTile(quote: o, selected: picked.value == o, onTap: busy.value ? null : () => picked.value = o),
                ),
            ],
          ]),
        ),
        if (!courier.value) KitBanner(text: dropoff != null ? tr.createCourierSellerChooses : tr.deliveryArrangeNote, tone: KitTone.info),
        if (error.value != null) ...[const Gap(8), KitBanner(text: error.value!, tone: KitTone.warn)],
        const Gap(12),
        PaymentBreakdownCard(
          breakdown: PaymentBreakdown.of(item: itemTotal, delivery: q?.total ?? 0, feeBearer: feeBearer),
          deliveryNote: courier.value ? null : (dropoff != null ? tr.createCourierSellerChooses : tr.deliveryArrangeNote),
        ),
        // For Send funds the seller still confirms the parcel, so the price is not yet final; the size note above says so.
        if (q != null && recipientPhone == null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr.deliveryPriceLocked, style: context.typo.bodySmall)),
        const Gap(14),
        if (courier.value && q == null)
          KitPrimaryButton(label: tr.deliverySeePrices, busy: busy.value, onPressed: ready.value ? seePrices : null)
        else
          KitPrimaryButton(
            // Buying from a shop or link goes on to payment; elsewhere the price is added to a deal still being set up.
            label: q == null && dropoff != null ? tr.done : listing != null || linkId != null || q == null ? tr.continueToPayment : tr.deliveryUsePrice,
            onPressed: () => Navigator.pop(context, q == null ? const BuyDeliveryChoice.arrange() : BuyDeliveryChoice.courier(q)),
          ),
        const Gap(12),
      ]),
    );
  }
}

/// Straight after a deal is made from a shop's offer: the buyer gives their address, sees courier prices with the
/// cheapest already picked, and the price goes on the deal before they pay. Backing out leaves the deal without delivery.
Future<void> addCourierToNewDeal(BuildContext context, WidgetRef ref, String agreementId, double itemTotal) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final me = ref.read(userProfileProvider).value;
  final choice = await CustomBottomSheet.show<BuyDeliveryChoice>(
    context: context,
    child: BuyDeliverySheet(agreementId: agreementId, itemTotal: itemTotal, buyerName: me == null ? null : '${me.firstName} ${me.lastName}'.trim(), buyerPhone: me?.phoneNumber),
  );
  final token = choice?.quote?.quoteToken;
  if (token == null) return;
  final r = await container.read(deliveryRepositoryProvider).action(agreementId, 'selectQuote', {'quoteToken': token});
  final failure = r.exceptionOrNull();
  if (failure != null) messenger.showSnackBar(SnackBar(content: Text(failureText(failure))));
  container.invalidate(agreementDetailsProvider(agreementId));
}

/// On a shop deal that is not paid yet: add courier delivery (if it was not added, or adding it failed), or take it off.
/// Returns true when the deal changed.
Future<bool> changeCourierDelivery(BuildContext context, WidgetRef ref, Agreement agreement) async {
  final id = agreement.id;
  if (id == null) return false;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  Map<String, dynamic> payload;
  if ((agreement.deliveryFee ?? 0) > 0) {
    payload = {'clear': true};
  } else {
    final me = ref.read(userProfileProvider).value;
    final choice = await CustomBottomSheet.show<BuyDeliveryChoice>(
      context: context,
      child: BuyDeliverySheet(agreementId: id, itemTotal: agreement.breakdown.item, buyerName: me == null ? null : '${me.firstName} ${me.lastName}'.trim(), buyerPhone: me?.phoneNumber),
    );
    if (choice?.quote == null) return false;
    payload = {'quoteToken': choice!.quote!.quoteToken};
  }
  final r = await container.read(deliveryRepositoryProvider).action(id, 'selectQuote', payload);
  final failure = r.exceptionOrNull();
  if (failure != null) {
    messenger.showSnackBar(SnackBar(content: Text(failureText(failure))));
    return false;
  }
  container.invalidate(agreementDetailsProvider(id));
  messenger.showSnackBar(SnackBar(content: Text(payload['clear'] == true ? tr.deliveryRemoved : tr.deliveryAdded)));
  return true;
}

/// A courier price the buyer picked on a seller's invite before accepting it. It is added to the deal once they accept.
final pendingCourierQuoteProvider = StateProvider.family<CourierQuote?, String>((ref, shortCode) => null);

/// The seller says where a courier collects from and how heavy the parcel is, so the buyer can see and pay a courier price.
class OfferCourierSheet extends HookConsumerWidget {
  const OfferCourierSheet({super.key, this.sellerName, this.sellerPhone, this.agreementId});
  final String? sellerName, sellerPhone;

  /// On a deal that already exists the sheet saves the offer itself and stays open until the server has answered, so a
  /// refusal is shown here, next to what was typed, and never lost behind the sheet. Without it (while a deal is being
  /// made) the sheet only hands back what was entered.
  final String? agreementId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final weight = useTextEditingController();
    final ready = useState(false);
    final busy = useState(false);
    final error = useState<String?>(null);
    useListenable(weight);
    final kg = double.tryParse(weight.text);
    // A pickup address the seller saved before: one tap instead of typing it again.
    final saved = ref.watch(savedPickupProvider).value;
    final useSaved = useState(true);
    final fromSaved = saved != null && useSaved.value;
    final ok = (fromSaved || ready.value) && kg != null && kg >= 0.1 && kg <= 50;
    Future<void> save() async {
      final Map<String, dynamic> payload = fromSaved
          ? {'useSaved': true, 'weightKg': kg, 'label': saved}
          : {'pickup': form.currentState!.place, 'weightKg': kg, 'label': form.currentState!.place!['address']};
      final id = agreementId;
      if (id == null) {
        Navigator.pop(context, payload);
        return;
      }
      busy.value = true;
      error.value = null;
      final r = await ref.read(deliveryRepositoryProvider).action(id, 'setPickup', Map.of(payload)..remove('label'));
      if (!context.mounted) return;
      busy.value = false;
      r.fold((_) => Navigator.pop(context, payload), (f) => error.value = failureText(f));
    }
    return SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.offerCourierTitle, style: context.typo.titleLarge),
        const Gap(6),
        Text(tr.offerCourierSheetHelp, style: context.typo.bodySmall),
        const Gap(12),
        if (saved != null) ...[
          KitChips(children: [
            DlvChip(label: tr.useSavedPickup, selected: useSaved.value, onTap: () => useSaved.value = true),
            DlvChip(label: tr.useNewPickup, selected: !useSaved.value, onTap: () => useSaved.value = false),
          ]),
          if (fromSaved) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(saved, style: context.typo.bodyMedium)),
          const Gap(8),
        ],
        // A saved address that only loads after the seller began typing never hides what they typed.
        Offstage(offstage: fromSaved, child: DeliveryAddressForm(key: form, nameLabel: tr.shopPickupName, initialName: sellerName, initialPhone: sellerPhone, onChanged: () { if (saved == null) useSaved.value = false; ready.value = form.currentState?.place != null; })),
        TextField(
          controller: weight,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(labelText: tr.listingWeightKg, helperText: tr.listingWeightHelp),
        ),
        const Gap(14),
        if (error.value != null) ...[KitBanner(key: const ValueKey('offer-courier-error'), text: error.value!, tone: KitTone.warn), const Gap(10)],
        KitPrimaryButton(label: tr.offerCourierSave, busy: busy.value, onPressed: ok && !busy.value ? save : null),
        const Gap(12),
      ]),
    );
  }
}

/// Seller side: offer courier delivery on a deal, change the pickup details, or ([stop]) stop offering it.
///
/// The deal page behind the sheet can be rebuilt while the sheet is open (the other person did something, or the deal
/// was re-read), which ends the page's own [ref]. Nothing after the first wait uses it: the sheet saves with its own,
/// and the refresh goes through the app's provider container, which outlives any one screen.
Future<void> offerCourier(BuildContext context, WidgetRef ref, Agreement agreement, {bool stop = false}) async {
  final id = agreement.id;
  if (id == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  if (stop) {
    final failure = (await container.read(deliveryRepositoryProvider).action(id, 'setPickup', {'clear': true})).exceptionOrNull();
    if (failure != null) {
      messenger.showSnackBar(SnackBar(content: Text(failureText(failure))));
      return;
    }
  } else {
    final me = ref.read(userProfileProvider).value;
    final saved = await CustomBottomSheet.show<Map<String, dynamic>>(
      context: context,
      child: OfferCourierSheet(agreementId: id, sellerName: me == null ? null : '${me.firstName} ${me.lastName}'.trim(), sellerPhone: me?.phoneNumber),
    );
    if (saved == null) return;
  }
  container.invalidate(agreementDetailsProvider(id));
  container.invalidate(savedPickupProvider);
  messenger.showSnackBar(SnackBar(content: Text(stop ? tr.offerCourierStopped : tr.offerCourierSaved)));
}

/// The seller's own saved pickup address as one line, or null when none is saved. Only ever their own.
final savedPickupProvider = FutureProvider.autoDispose<String?>((ref) async {
  final r = await ref.watch(deliveryRepositoryProvider).action('-', 'myPickup');
  return r.getOrNull()?['address'] as String?;
});

/// Courier details chosen while creating a deal, sent with the create so they go on in the same step:
/// a price the buyer picked (Send funds), or the pickup and weight a seller offers (request payment).
class CreateCourier {
  const CreateCourier({this.quote, this.offer});
  final CourierQuote? quote;
  final Map<String, dynamic>? offer;
}

final createCourierProvider = StateProvider<CreateCourier?>((ref) => null);

/// What the seller settles about courier while accepting a deal: confirm the parcel, correct its weight, or offer courier.
class AcceptCourier {
  const AcceptCourier({this.confirmed = false, this.newWeightKg, this.offer});
  final bool confirmed;
  final double? newWeightKg;
  final Map<String, dynamic>? offer;
}

final acceptCourierProvider = StateProvider.family<AcceptCourier?, String>((ref, shortCode) => null);

/// Seller side, on the deal page: confirm the parcel the buyer's courier price was worked out for, or correct its weight.
/// The way back if this could not be finished while accepting.
Future<void> confirmParcel(BuildContext context, WidgetRef ref, Agreement agreement, {bool change = false}) async {
  final id = agreement.id;
  if (id == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  double? kg;
  if (change) {
    final c = TextEditingController();
    kg = await showDialog<double>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr.parcelWeightPrompt),
        content: TextField(controller: c, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))], decoration: const InputDecoration(suffixText: 'kg')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr.cancel)),
          FilledButton(onPressed: () { final v = double.tryParse(c.text); if (v != null && v >= 0.1 && v <= 50) Navigator.pop(d, v); }, child: Text(tr.save)),
        ],
      ),
    );
    if (kg == null) return;
  }
  final failure = (await container.read(deliveryRepositoryProvider).action(id, 'confirmParcel', {if (kg != null) 'weightKg': kg})).exceptionOrNull();
  if (failure != null) {
    messenger.showSnackBar(SnackBar(content: Text(failureText(failure))));
    return;
  }
  container.invalidate(agreementDetailsProvider(id));
}

/// The Nigerian state named in a saved search area ("Ikeja, Lagos" → Lagos), or null when it names none.
String? stateInArea(Map<String, dynamic>? area) {
  final text = [area?['label'], area?['area'], area?['typed']].whereType<String>().join(', ').toLowerCase();
  if (text.isEmpty) return null;
  if (RegExp(r'\babuja\b').hasMatch(text)) return 'FCT Abuja';
  for (final s in nigerianStates) {
    if (RegExp('\\b${RegExp.escape(s.toLowerCase())}\\b').hasMatch(text)) return s;
  }
  return null;
}
