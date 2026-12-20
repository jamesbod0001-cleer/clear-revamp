import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart' show savedPickupProvider;
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart' show nigerianStates;
import 'package:cleer/ui/delivery/widgets/parcel_sizes.dart';
import 'package:cleer/ui/delivery/widgets/delivery_chip.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart' show DeliveryTopUpCard;
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

enum ShipMode { courier, rider, bus, meetup }

/// Seller's "Send item": pick how the item travels, fill in that method's details,
/// add a packing photo, and confirm. One screen, laid out like the prototype's ship sheet.
class MarkAsShippedView extends HookConsumerWidget {
  const MarkAsShippedView({super.key, required this.agreementId, required this.amount, this.buyerName, this.itemName, this.asStaff = false, this.notice});
  final String agreementId;
  /// Why the seller is here again: the last delivery failed or came back. Shown above the form with the next step.
  final String? notice;
  final double amount;
  /// Shop staff with the Shipping role: they can't read the deal, and any courier cost is the shop owner's, not theirs.
  final bool asStaff;
  final String? buyerName, itemName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Opens on the way the seller already chose: the method of a delivery that failed or came back, otherwise what
    // they picked before the buyer paid (delivering it themselves opens on their own rider).
    final mode = useState(startShipMode(
      lastMethod: ref.read(agreementDeliveryProvider(agreementId)).value?.shipment?.method,
      deliveryChoice: ref.read(agreementDetailsProvider(agreementId)).value?.deliveryChoice,
    ));
    final packing = useState<List<String>>([]);
    final uploading = useState(false);
    final ctl = ref.read(agreementDeliveryProvider(agreementId).notifier);
    final buyer = (buyerName ?? '').trim().isEmpty ? tr.shipTheBuyer : buyerName!.trim();

    /// Returns null on success, or the message to show under the button.
    Future<String?> run(String action, Map<String, dynamic> payload) async {
      final root = Navigator.of(context, rootNavigator: true).context;
      try {
        final r = await ctl.run(action, {...payload, if (packing.value.isNotEmpty) 'packingPhotoKeys': packing.value, ...await currentPosition()});
        final link = r['riderLink'];
        // The rider is texted the link; the sender can also put it in the rider's WhatsApp with one tap.
        if (action == 'assignRider' && link is String && root.mounted) {
          final shipment = r['shipment'] as Map?;
          await showRiderLinkDialog(root, link, smsFailed: r['notificationSent'] == false && r['whatsappSent'] != true, sentBySms: r['notificationSent'] == true,
              whatsappSent: r['whatsappSent'] == true, riderPhone: (shipment?['riderPhone'] ?? payload['phone']) as String?, riderRef: shipment?['riderRef'] as String?);
        }
        return null;
      } catch (e) {
        return failureText(e);
      }
    }

    Future<void> addPacking() async {
      uploading.value = true;
      try {
        final keys = await pickAndUploadPhotos(context, ref, scope: 'packing');
        if (keys != null) packing.value = [...packing.value, ...keys];
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) uploading.value = false;
      }
    }

    final tiles = [
      (ShipMode.courier, PhosphorIconsBold.truck, tr.courier, tr.courierExamples),
      (ShipMode.rider, PhosphorIconsBold.moped, tr.myRider, tr.anyPhoneNoApp),
      (ShipMode.bus, PhosphorIconsBold.bus, tr.busPark, tr.busExamples),
      (ShipMode.meetup, PhosphorIconsBold.handshake, tr.inPerson, tr.meetAndHandOver),
    ];

    final packingTile = KitProofTile(
      icon: PhosphorIconsBold.cameraPlus,
      title: packing.value.isEmpty ? tr.shipAddPackingPhoto : tr.shipPackingPhotoAdded(packing.value.length),
      subtitle: tr.shipPackingPhotoHelp,
      done: packing.value.isNotEmpty,
      busy: uploading.value,
      onTap: addPacking,
    );

    // Prototype inputs: 50px, grey fill, hairline border, placeholder instead of a floating label.
    OutlineInputBorder border(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c));
    final inputs = Theme.of(context).copyWith(
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.grayComponent,
        isDense: true,
        floatingLabelBehavior: FloatingLabelBehavior.never,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        labelStyle: const TextStyle(fontSize: 14, color: AppColors.grey500),
        hintStyle: const TextStyle(fontSize: 14, color: AppColors.grey500),
        helperStyle: const TextStyle(fontSize: 12, color: AppColors.grey600),
        border: border(AppColors.outline),
        enabledBorder: border(AppColors.outline),
        disabledBorder: border(AppColors.outline),
        focusedBorder: border(AppColors.brandDeep),
      ),
      textTheme: Theme.of(context).textTheme.copyWith(bodyLarge: Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 14)),
    );
    return Theme(
      data: inputs,
      child: ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 36),
      children: [
        Text(tr.markAsShipped, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
        const Gap(4),
        Text(
          itemName == null || itemName!.trim().isEmpty ? tr.howAreYouSendingIt : tr.shipHowAreYouSending(buyer, itemName!.trim()),
          style: const TextStyle(fontSize: 14, height: 1.3, color: AppColors.grey700),
        ),
        const Gap(4),
        Text(asStaff ? tr.shipStaffHeldNote : tr.shipBuyerMoneyHeld(naira(amount)), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        if (notice != null) ...[const Gap(12), KitBanner(key: const ValueKey('lastDeliveryNotice'), text: notice!, tone: KitTone.warn, icon: PhosphorIconsFill.arrowUUpLeft)],
        // The buyer's address, now that they have paid and the seller is taking it there themselves (or abroad with a
        // carrier they book). A Cleer-booked courier gets it from the server instead, so it is not shown then.
        if (ref.watch(agreementDeliveryProvider(agreementId)).value?.buyerAddress case final to?) ...[
          const Gap(12),
          BuyerAddressCard(place: to),
        ],
        const Gap(16),
        // Prototype v2: the four ways in one row; what each means is read out and shown under the row for the one picked.
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, t) in tiles.indexed) ...[
            if (i > 0) const Gap(8),
            Expanded(child: _ModeTile(icon: t.$2, title: t.$3, subtitle: t.$4, selected: mode.value == t.$1, onTap: () => mode.value = t.$1)),
          ],
        ]),
        const Gap(6),
        Text(tiles.firstWhere((t) => t.$1 == mode.value).$4, style: const TextStyle(fontSize: 12, height: 1.3, color: AppColors.grey600)),
        const Gap(8),
        const Gap(8),
        switch (mode.value) {
          ShipMode.courier => _CourierForm(key: const ValueKey('courier'), agreementId: agreementId, asStaff: asStaff, packing: packing.value, packingTile: packingTile, run: run),
          ShipMode.rider => AssignRiderSheet(
              key: const ValueKey('rider'),
              addressHeldByCleer: addressHeldByCleer(ref, agreementId),
              // Staff fill in the shop's pickup, not an address saved on their own account; the rider's text names the
              // owner, so staff see "the seller" rather than their own name in the preview.
              pickupPrefill: asStaff ? ref.watch(agreementDeliveryProvider(agreementId)).value?.shopPickup : ref.watch(savedPickupProvider).value,
              sellerName: asStaff ? null : ref.watch(userProfileProvider).value?.firstName,
              canPayThroughCleer: !asStaff,
              // Delivery money the buyer paid that no courier was booked with: the rider is paid from it.
              heldDelivery: ref.watch(agreementDeliveryProvider(agreementId)).value?.paidDeliveryFee ?? 0,
              embedded: true,
              buyerName: buyer,
              requirePackingPhoto: true,
              hasPackingPhoto: packing.value.isNotEmpty,
              packingTile: packingTile,
              onAssign: (p) => run('assignRider', p),
            ),
          ShipMode.bus => _BusForm(key: const ValueKey('bus'), amount: amount, buyerName: buyer, packing: packing.value, packingTile: packingTile, run: run),
          ShipMode.meetup => _SellerMeetupInfo(key: const ValueKey('meetup'), agreementId: agreementId, buyerName: buyer, asStaff: asStaff),
        },
      ],
      ),
    );
  }
}

/// The tab "Send item" opens on. A delivery already tried on this deal wins; then the seller's choice before payment.
ShipMode startShipMode({DeliveryMethod? lastMethod, String? deliveryChoice}) => switch (lastMethod) {
      DeliveryMethod.rider => ShipMode.rider,
      DeliveryMethod.bus => ShipMode.bus,
      DeliveryMethod.meetup => ShipMode.meetup,
      DeliveryMethod.courier => ShipMode.courier,
      null => deliveryChoice == 'SELF' ? ShipMode.rider : ShipMode.courier,
    };

class _ModeTile extends StatelessWidget {
  const _ModeTile({required this.icon, required this.title, required this.subtitle, required this.selected, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        hint: subtitle,
        child: Material(
          color: selected ? AppColors.brandTint : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: selected ? AppColors.brandDeep : AppColors.border, width: selected ? 1.5 : 1),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              child: Column(children: [
                PhosphorIcon(icon, size: 24, color: AppColors.secondary),
                const Gap(6),
                Text(title, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
              ]),
            ),
          ),
        ),
      );
}

/// Shown under a form's button: the server's error in red, or what is still missing in grey.
class ShipFormNote extends StatelessWidget {
  const ShipFormNote({super.key, this.error, this.missing});
  final String? error, missing;
  @override
  Widget build(BuildContext context) {
    final text = error ?? missing;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(text, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: error != null ? AppColors.error : AppColors.grey800)),
    );
  }
}

// ---------------------------------------------------------------- Courier

/// Whether Cleer holds the buyer's address, so no form asks the seller for it. The delivery reply says so for everyone
/// (shop staff can't read the deal); the deal itself is the fallback while it loads.
bool addressHeldByCleer(WidgetRef ref, String agreementId) =>
    ref.watch(agreementDeliveryProvider(agreementId)).value?.addressHeld ?? ref.watch(agreementDetailsProvider(agreementId)).value?.hasDeliveryAddress ?? false;

const _sizes = parcelSizes;

class _CourierForm extends HookConsumerWidget {
  const _CourierForm({super.key, required this.agreementId, required this.asStaff, required this.packing, required this.packingTile, required this.run});
  final String agreementId;
  final bool asStaff;
  final List<String> packing;
  final Widget packingTile;
  final Future<String?> Function(String, Map<String, dynamic>) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = useState(true);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitSegments<bool>(
        items: [(true, tr.shipBookInCleer, null), (false, tr.shipBookedAlready, null)],
        value: book.value,
        onChanged: (v) => book.value = v,
      ),
      const Gap(14),
      if (book.value)
        _CourierBooking(agreementId: agreementId, asStaff: asStaff, packing: packing, packingTile: packingTile, run: run)
      else
        _CourierWaybill(agreementId: agreementId, packing: packing, packingTile: packingTile, run: run, buyerPaidFee: ref.watch(agreementDeliveryProvider(agreementId)).value?.paidDeliveryFee ?? 0),
    ]);
  }
}

class _CourierBooking extends HookConsumerWidget {
  const _CourierBooking({required this.agreementId, required this.asStaff, required this.packing, required this.packingTile, required this.run});
  final String agreementId;
  final bool asStaff;
  final List<String> packing;
  final Widget packingTile;
  final Future<String?> Function(String, Map<String, dynamic>) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The buyer paid for a courier with the item: book with that money instead of asking for addresses again.
    // The delivery reply says what is held; the deal itself is the fallback, and shop staff can't read it.
    final paid = ref.watch(agreementDeliveryProvider(agreementId)).value?.paidDeliveryFee ?? ref.watch(agreementDetailsProvider(agreementId)).value?.deliveryFee ?? 0;
    if (paid > 0) return _PaidCourierBooking(agreementId: agreementId, asStaff: asStaff, paid: paid, packing: packing, packingTile: packingTile, run: run);
    // The buyer gave their address when the deal was made: the server prices to it, so it is not asked for again.
    final heldAddress = addressHeldByCleer(ref, agreementId);
    final pickup = useTextEditingController();
    final dropoff = useTextEditingController();
    final buyerPhone = useTextEditingController();
    final pickupPhone = useTextEditingController();
    // Couriers need a person's name to call; without one they use the address line.
    final pickupName = useTextEditingController();
    final buyerName = useTextEditingController();
    // Signed prices last 30 minutes; older ones are fetched again instead of failing at the final tap.
    final fetchedAt = useState<DateTime?>(null);
    // Couriers price by state, and people rarely type it: without one, some couriers offer nothing at all.
    final pickupState = useState<String?>(null);
    final dropoffState = useState<String?>(null);
    final size = useState('S');
    final weight = useTextEditingController();
    final dims = [useTextEditingController(), useTextEditingController(), useTextEditingController()];
    final quotes = useState<List<CourierQuote>?>(null);
    final picked = useState<CourierQuote?>(null);
    final busy = useState(false);
    final error = useState<String?>(null);
    for (final c in [pickup, dropoff, weight, ...dims]) {
      useListenable(c);
    }
    void reset() {
      if (quotes.value != null) {
        quotes.value = null;
        picked.value = null;
      }
    }

    useEffect(() {
      final all = [pickup, dropoff, buyerPhone, pickupPhone, pickupName, buyerName, weight, ...dims];
      for (final c in all) {
        c.addListener(reset);
      }
      return () {
        for (final c in all) {
          c.removeListener(reset);
        }
      };
    }, const []);

    final custom = size.value == 'X';
    final preset = _sizes.where((s) => s.$1 == size.value).firstOrNull;
    final kg = custom ? double.tryParse(weight.text) : preset?.$2;
    final lwh = custom ? dims.map((c) => double.tryParse(c.text)).toList() : preset?.$3.map<double?>((v) => v).toList();
    final sizeOk = kg != null && kg >= 0.1 && kg <= 50 && lwh != null && lwh.every((v) => v != null && v >= 1 && v <= 200);
    final phoneProblem = pickupPhone.text.trim().isNotEmpty && !nigerianPhoneOk(pickupPhone.text)
        ? tr.shipPickupPhoneInvalid
        : buyerPhone.text.trim().isNotEmpty && !nigerianPhoneOk(buyerPhone.text)
            ? tr.shipBuyerPhoneInvalid
            : null;
    final missing = phoneProblem ?? (pickup.text.trim().isEmpty || pickupState.value == null
        ? tr.shipNeedsPickup
        : !heldAddress && (dropoff.text.trim().isEmpty || dropoffState.value == null)
            ? tr.shipNeedsDropoff
            : !sizeOk
                ? tr.shipNeedsSize
                : quotes.value != null && picked.value == null
                    ? tr.shipPickACourier
                    : picked.value != null && packing.isEmpty
                        ? tr.shipNeedsPackingPhoto
                        : null);

    Map<String, dynamic> place(TextEditingController c, String? state, [String? phone, String? contact]) => {
          'name': c.text.trim(), 'address': c.text.trim(), 'state': ?state,
          if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
          if (contact != null && contact.trim().isNotEmpty) 'contactName': contact.trim(),
        };

    Future<void> getQuotes() async {
      busy.value = true;
      error.value = null;
      final r = await ref.read(deliveryRepositoryProvider).action(agreementId, 'quotes', {
        'pickup': place(pickup, pickupState.value, pickupPhone.text, pickupName.text),
        if (!heldAddress) 'dropoff': place(dropoff, dropoffState.value, buyerPhone.text, buyerName.text),
        'weightKg': kg,
        'dimensions': {'length': lwh![0], 'width': lwh[1], 'height': lwh[2]},
      });
      if (!context.mounted) return;
      busy.value = false;
      r.fold((m) {
        final list = ((m['quotes'] as List?) ?? []).map((q) => CourierQuote.fromJson(Map<String, dynamic>.from(q))).toList()
          ..sort((a, b) => a.price.compareTo(b.price));
        quotes.value = list;
        fetchedAt.value = DateTime.now();
        picked.value = list.isEmpty ? null : list.first;
        if (list.isEmpty) error.value = tr.noCourierCoversThisRouteRight;
      }, (f) => error.value = failureText(f));
    }

    final list = quotes.value ?? const <CourierQuote>[];
    final cheapest = list.isEmpty ? null : list.first;
    final timed = list.where((q) => q.etaHours != null).toList()..sort((a, b) => a.etaHours!.compareTo(b.etaHours!));
    final fastest = timed.length > 1 && timed.first != cheapest ? timed.first : null;

    // The buyer paid nothing for a courier and the owner hasn't paid one in: staff are told before they fill the form,
    // not after they pick a price they can't book.
    final ownerMustPay = asStaff && (ref.watch(agreementDeliveryProvider(agreementId)).value?.sellerPaidUnused ?? 0) <= 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (ownerMustPay) ...[KitBanner(key: const ValueKey('staffUnpaidCourier'), text: tr.staffUnpaidCourierNote, tone: KitTone.info), const Gap(12)],
      TextField(controller: pickup, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.pickupAddress)),
      const Gap(8),
      _StatePicker(key: const ValueKey('pickup-state'), value: pickupState.value, enabled: !busy.value, onChanged: (v) { reset(); pickupState.value = v; }),
      const Gap(8),
      TextField(key: const ValueKey('pickup-phone'), controller: pickupPhone, enabled: !busy.value, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.yourPhoneForPickup)),
      const Gap(8),
      TextField(key: const ValueKey('pickup-name'), controller: pickupName, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.shipPickupNameLabel)),
      const Gap(8),
      if (heldAddress)
        Text(tr.shipToBuyersAddress, style: context.typo.bodySmall.copyWith(color: AppColors.grey700))
      else ...[
        TextField(controller: dropoff, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.buyerSDeliveryAddress)),
        const Gap(8),
        _StatePicker(key: const ValueKey('dropoff-state'), value: dropoffState.value, enabled: !busy.value, onChanged: (v) { reset(); dropoffState.value = v; }),
        const Gap(8),
        TextField(controller: buyerPhone, enabled: !busy.value, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.buyerSPhoneForTheCourier)),
        const Gap(8),
        TextField(key: const ValueKey('buyer-name'), controller: buyerName, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.shipBuyerNameLabel)),
      ],
      const Gap(14),
      KitLabel(tr.shipSize),
      KitChips(children: [
        for (final (k, label) in [for (final s in _sizes) (s.$1, parcelSizeLabel(s.$1)), ('X', tr.shipSizeExact)])
          DlvChip(label: label, selected: size.value == k, onTap: busy.value ? null : () { reset(); size.value = k; }),
      ]),
      if (custom) ...[
        const Gap(10),
        Row(children: [
          for (final (i, label) in [tr.shipWeightKg, tr.courierParcelLength, tr.courierParcelWidth, tr.courierParcelHeight].indexed) ...[
            if (i > 0) const Gap(6),
            Expanded(
              child: TextField(
                controller: i == 0 ? weight : dims[i - 1],
                enabled: !busy.value,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(labelText: label),
              ),
            ),
          ],
        ]),
      ],
      if (list.isNotEmpty) ...[
        const Gap(14),
        KitLabel(tr.shipChooseCourier),
        for (final q in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CourierQuoteTile(
              quote: q,
              tag: q == cheapest ? tr.shipCheapest : q == fastest ? tr.shipFastest : null,
              selected: picked.value == q,
              onTap: busy.value ? null : () => picked.value = q,
            ),
          ),
        KitBanner(text: tr.shipCourierFeeNote, tone: KitTone.info),
      ],
      if (picked.value != null) ...[const Gap(12), packingTile],
      const Gap(14),
      if (picked.value == null)
        KitPrimaryButton(label: tr.getPrices, busy: busy.value, onPressed: missing == null ? getQuotes : null)
      else
        KitPrimaryButton(
          label: tr.shipBookPickup(picked.value!.providerName, naira(picked.value!.total)),
          busy: busy.value,
          onPressed: missing == null
              ? () async {
                  if (fetchedAt.value != null && DateTime.now().difference(fetchedAt.value!) > const Duration(minutes: 29)) {
                    quotes.value = null;
                    picked.value = null;
                    error.value = tr.pricesExpiredGetAgain;
                    return;
                  }
                  // The buyer paid nothing for delivery on this deal, so the seller pays the courier into Cleer first.
                  final st = ref.read(agreementDeliveryProvider(agreementId)).value;
                  if (picked.value!.total > (st?.sellerPaidUnused ?? 0)) {
                    if (asStaff) { error.value = tr.shipStaffCannotPay; return; }
                    // Only what their earlier payment doesn't cover (the price may have gone up since).
                    await paySellerCourier(context, ref, agreementId, picked.value!, picked.value!.total - (st?.sellerPaidUnused ?? 0), buyerPaidSome: false);
                    return;
                  }
                  busy.value = true;
                  error.value = null;
                  final failure = await run('bookCourier', {'quoteToken': picked.value!.quoteToken});
                  if (!context.mounted) return;
                  busy.value = false;
                  error.value = failure;
                }
              : null,
        ),
      if (ref.watch(agreementDeliveryProvider(agreementId)).value?.sellerPayment case final p? when !ref.watch(agreementDeliveryProvider(agreementId)).value!.sellerPaymentUsed) ...[const Gap(8), SellerPaymentCard(payment: p, asStaff: asStaff)],
      ShipFormNote(error: error.value, missing: busy.value ? null : missing),
    ]);
  }
}

class CourierQuoteTile extends StatelessWidget {
  const CourierQuoteTile({super.key, required this.quote, required this.selected, required this.onTap, this.tag, this.note});
  /// A line under the service name, such as who pays for this option.
  final String? note;
  final CourierQuote quote;
  final bool selected;
  final VoidCallback? onTap;
  final String? tag;
  @override
  Widget build(BuildContext context) {
    final words = quote.providerName.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final initials = words.isEmpty ? '?' : words.length == 1 ? words.first.substring(0, words.first.length.clamp(1, 2)).toUpperCase() : (words[0][0] + words[1][0]).toUpperCase();
    final eta = quote.etaHours == null
        ? null
        : quote.etaHours! <= 12
            ? tr.shipEtaSameDay
            : tr.shipEtaDays((quote.etaHours! / 24).ceil());
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.brandTint : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: selected ? AppColors.brandDeep : AppColors.outline, width: selected ? 1.5 : 1)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: selected ? Colors.white : AppColors.brandTint, borderRadius: BorderRadius.circular(11)),
                child: Text(initials, style: context.typo.labelMedium.copyWith(color: AppColors.secondary, fontWeight: FontWeight.w700)),
              ),
              const Gap(10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(quote.providerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600))),
                    if (tag != null) ...[const Gap(6), KitPill(tag!, tone: KitTone.good)],
                  ]),
                  Text([quote.serviceName, if (eta != null) eta].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                  if (note != null) Text(note!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: AppColors.blue800)),
                ]),
              ),
              const Gap(8),
              Text(naira(quote.total), style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
            ]),
          ),
        ),
      ),
    );
  }
}

const _carriers = ['GIG', 'Kwik', 'Sendbox', 'DHL', 'Red Star'];

class _CourierWaybill extends HookConsumerWidget {
  const _CourierWaybill({required this.agreementId, required this.packing, required this.packingTile, required this.run, this.buyerPaidFee = 0});
  final String agreementId;
  final List<String> packing;
  final Widget packingTile;
  final Future<String?> Function(String, Map<String, dynamic>) run;
  /// What the buyer paid Cleer for a courier: it becomes the seller's once they send it with their own.
  final double buyerPaidFee;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slip = useState<String?>(null);
    final uploading = useState(false);
    final carrier = useState<String?>('GIG');
    final other = useTextEditingController();
    final waybill = useTextEditingController();
    final busy = useState(false);
    final error = useState<String?>(null);
    useListenable(other);
    useListenable(waybill);
    // The seller is taking it to their own courier, so they need where it goes (and the buyer's phone) now, before
    // there is a waybill. Asked for once when this form opens; never shown while a Cleer courier has the parcel.
    final st = ref.watch(agreementDeliveryProvider(agreementId)).value;
    final shownAbove = st?.buyerAddress != null;
    final held = addressHeldByCleer(ref, agreementId);
    final address = useState<Map<String, dynamic>?>(null);
    final addressError = useState<String?>(null);
    useEffect(() {
      if (!held || shownAbove) return null;
      Future.microtask(() async {
        final r = await ref.read(deliveryRepositoryProvider).action(agreementId, 'ownCourierAddress');
        if (!context.mounted) return;
        r.fold((m) => address.value = m['buyerAddress'] is Map ? Map<String, dynamic>.from(m['buyerAddress'] as Map) : null, (f) => addressError.value = failureText(f));
      });
      return null;
    }, [held, shownAbove]);
    final name = carrier.value ?? other.text.trim();
    final number = waybill.text.replaceAll(RegExp(r'\s'), '').toUpperCase();
    final missing = name.length < 2
        ? tr.shipNeedsCourierName
        : !RegExp(r'^[A-Z0-9][A-Z0-9-]{3,39}$').hasMatch(number)
            ? tr.shipNeedsWaybill
            : packing.isEmpty
                ? tr.shipNeedsPackingPhoto
                : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (address.value != null) ...[
        BuyerAddressCard(key: const ValueKey('ownCourierAddress'), place: address.value!),
        const Gap(6),
        Text(tr.dlvOwnCourierAddressHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        const Gap(14),
      ] else if (addressError.value != null) ...[KitBanner(text: addressError.value!, tone: KitTone.warn), const Gap(14)],
      KitLabel(tr.courier),
      KitChips(children: [
        for (final c in _carriers) DlvChip(label: c, selected: carrier.value == c, onTap: busy.value ? null : () => carrier.value = c),
        DlvChip(label: tr.shipOtherCourier, selected: carrier.value == null, onTap: busy.value ? null : () => carrier.value = null),
      ]),
      if (carrier.value == null) ...[
        const Gap(10),
        TextField(controller: other, enabled: !busy.value, maxLength: 50, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.shipCourierName, counterText: '')),
      ],
      const Gap(10),
      TextField(
        controller: waybill,
        enabled: !busy.value,
        autocorrect: false,
        textCapitalization: TextCapitalization.characters,
        decoration: InputDecoration(labelText: tr.waybillNumber, helperText: tr.shipWaybillHelp(name.isEmpty ? tr.courier : name)),
      ),
      const Gap(12),
      // The courier's receipt: optional, but it is what Cleer looks at if the buyer says it never came.
      KitProofTile(
        icon: PhosphorIconsBold.receipt,
        title: slip.value == null ? tr.shipWaybillSlipPhoto : tr.shipWaybillSlipAdded,
        subtitle: tr.shipWaybillSlipHelp,
        done: slip.value != null,
        busy: uploading.value,
        onTap: uploading.value || busy.value
            ? null
            : () async {
                uploading.value = true;
                try {
                  final k = await pickAndUploadPhotos(context, ref, scope: 'waybill', max: 1);
                  if (k != null && k.isNotEmpty) slip.value = k.first;
                } catch (e) {
                  if (context.mounted) error.value = failureText(e);
                } finally {
                  if (context.mounted) uploading.value = false;
                }
              },
      ),
      const Gap(8),
      packingTile,
      if (buyerPaidFee > 0) ...[const Gap(10), KitBanner(text: tr.shipOwnCourierFeeYours(naira(buyerPaidFee)), tone: KitTone.good)],
      const Gap(14),
      KitPrimaryButton(
        label: tr.markAsShipped,
        busy: busy.value,
        onPressed: missing == null && !uploading.value
            ? () async {
                busy.value = true;
                error.value = null;
                final failure = await run('attachDomesticTracking', {'carrier': name, 'trackingNumber': number, if (slip.value != null) 'waybillPhotoKey': slip.value});
                if (!context.mounted) return;
                busy.value = false;
                error.value = failure;
              }
            : null,
      ),
      ShipFormNote(error: error.value, missing: busy.value ? null : missing),
      const Gap(4),
      Center(
        child: TextButton.icon(
          icon: PhosphorIcon(PhosphorIconsBold.airplaneTilt, size: 16),
          label: Text(tr.addOverseasTracking),
          onPressed: busy.value
              ? null
              : () => showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => OverseasTrackingDialog(onSave: (payload) async {
                      final failure = await run('attachInternationalTracking', payload);
                      if (failure != null) throw failure;
                    }),
                  ),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- Bus

const _busCompanies = ['GUO', 'ABC', 'Chisco', 'Peace Mass', 'God is Good', 'Young Shall Grow', 'Libra', 'Efex', 'Ifesinachi', 'Cross Country', 'Okeyson'];

class _BusForm extends HookConsumerWidget {
  const _BusForm({super.key, required this.amount, required this.buyerName, required this.packing, required this.packingTile, required this.run});
  final double amount;
  final String buyerName;
  final List<String> packing;
  final Widget packingTile;
  final Future<String?> Function(String, Map<String, dynamic>) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final company = useState<String?>('GUO');
    final other = useTextEditingController();
    final driver = useTextEditingController();
    final origin = useTextEditingController();
    final dest = useTextEditingController();
    final plate = useTextEditingController();
    final agent = useTextEditingController();
    final waybill = useTextEditingController();
    final slip = useState<String?>(null);
    final video = useState<String?>(null);
    final uploading = useState<String?>(null);
    final busy = useState(false);
    final error = useState<String?>(null);
    // Who the parcel is waybilled to (who may collect it) and when it should reach the park.
    final collector = useTextEditingController(text: buyerName);
    final etaDays = useState(1);
    final more = useState(false);
    // Every field the "what's missing" line reads is listened to, so the hint updates as the seller types.
    for (final c in [other, dest, plate, waybill, driver, agent, collector]) {
      useListenable(c);
    }
    final private = company.value == null;
    final name = private ? other.text.trim() : company.value!;

    Future<void> upload(String what, Future<void> Function() f) async {
      uploading.value = what;
      error.value = null;
      try {
        await f();
      } catch (e) {
        if (context.mounted) error.value = failureText(e);
      } finally {
        if (context.mounted) uploading.value = null;
      }
    }

    final missing = name.isEmpty
        ? tr.shipNeedsBusCompany
        : dest.text.trim().isEmpty
            ? tr.shipNeedsDestinationPark
            : waybill.text.trim().isEmpty
                ? tr.shipNeedsWaybill
                : slip.value == null
                    ? tr.shipNeedsWaybillSlip
                    : packing.isEmpty
                        ? tr.shipNeedsPackingPhoto
                        : !private && agent.text.trim().isEmpty
                            ? tr.busNeedsAgentPhone
                        // A bus the app doesn't list has no park agent: the driver is who the buyer calls.
                        : private && driver.text.trim().isEmpty
                            ? tr.dlvBusNeedsDriverPhone
                        : driver.text.trim().isNotEmpty && !mobileNumberOk(driver.text)
                            ? tr.busDriverPhoneInvalid
                            : agent.text.trim().isNotEmpty && !mobileNumberOk(agent.text)
                                ? tr.busAgentPhoneInvalid
                                : null;
    final destName = dest.text.trim().isEmpty ? tr.shipThePark : dest.text.trim();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitLabel(tr.busCompany),
      KitChips(children: [
        for (final c in _busCompanies) DlvChip(label: c, selected: company.value == c, onTap: busy.value ? null : () => company.value = c),
        DlvChip(label: tr.shipOtherBus, icon: PhosphorIconsBold.plus, selected: private, onTap: busy.value ? null : () => company.value = null),
      ]),
      const Gap(4),
      Text(tr.shipBusAnySize, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      if (private) ...[
        const Gap(10),
        TextField(controller: other, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.shipBusName)),
        const Gap(8),
        TextField(controller: driver, enabled: !busy.value, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.shipDriverPhone, prefixText: '+234 ')),
      ],
      const Gap(10),
      TextField(controller: dest, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.shipToPark)),
      const Gap(8),
      TextField(controller: waybill, enabled: !busy.value, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: tr.waybillNumber)),
      if (!private) ...[
        const Gap(8),
        TextField(controller: agent, enabled: !busy.value, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.shipAgentPhone)),
      ],
      const Gap(12),
      KitProofTile(
        icon: PhosphorIconsBold.receipt,
        title: slip.value == null ? tr.shipWaybillSlipPhoto : tr.shipWaybillSlipAdded,
        subtitle: tr.shipWaybillSlipHelp,
        done: slip.value != null,
        busy: uploading.value == 'slip',
        onTap: uploading.value != null
            ? null
            : () => upload('slip', () async {
                  final k = await pickAndUploadPhotos(context, ref, scope: 'waybill', max: 1);
                  if (k != null && k.isNotEmpty) slip.value = k.first;
                }),
      ),
      const Gap(8),
      packingTile,
      const Gap(4),
      // Everything the server does not need: where it left from, the plate, who collects, when it lands, a video.
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('busMoreDetails'),
          onPressed: () => more.value = !more.value,
          icon: PhosphorIcon(more.value ? PhosphorIconsBold.caretUp : PhosphorIconsBold.caretDown, size: 14),
          label: Text(tr.shipMoreDetails),
        ),
      ),
      // Kept in the tree while closed, so what was typed there is still sent.
      Offstage(
        offstage: !more.value,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: TextField(controller: origin, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.shipFromPark))),
            const Gap(8),
            Expanded(child: TextField(controller: plate, enabled: !busy.value, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: tr.shipBusPlate, hintText: 'LSR-482-XA'))),
          ]),
          if (private) ...[
            const Gap(8),
            TextField(controller: agent, enabled: !busy.value, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.shipAgentPhone)),
          ],
          const Gap(8),
          TextField(controller: collector, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.busCollectorName, helperText: tr.busCollectorHelp)),
          const Gap(8),
          KitLabel(tr.busArrives),
          KitChips(children: [
            for (final (d, label) in [(0, tr.busToday), (1, tr.busTomorrow), (3, tr.busTwoThreeDays)])
              DlvChip(label: label, selected: etaDays.value == d, onTap: busy.value ? null : () => etaDays.value = d),
          ]),
          const Gap(12),
          KitProofTile(
            icon: PhosphorIconsBold.videoCamera,
            title: video.value == null ? tr.shipPackingVideoRecommended : tr.shipPackingVideoAdded,
            subtitle: tr.oneTakeShowTheItemWorking,
            done: video.value != null,
            busy: uploading.value == 'video',
            onTap: uploading.value != null
                ? null
                : () => upload('video', () async {
                      final v = await pickPackingVideo();
                      if (v != null) video.value = await ref.uploadProof(v, folder: 'deliveries', scope: 'packing-video');
                    }),
          ),
          const Gap(8),
        ]),
      ),
      KitBanner(text: tr.shipBusHowItWorks(buyerName, destName), tone: KitTone.info, icon: PhosphorIconsFill.bus),
      if (amount > 300000) ...[
        const Gap(8),
        KitBanner(text: tr.shipBusHighValue(buyerName), tone: KitTone.bad),
      ],
      const Gap(14),
      KitPrimaryButton(
        label: tr.shipConfirmBusDropOff,
        busy: busy.value,
        onPressed: missing == null && uploading.value == null
            ? () async {
                busy.value = true;
                error.value = null;
                final failure = await run('registerBus', {
                  'busCompany': name,
                  'originPark': origin.text.trim(),
                  'destinationPark': dest.text.trim(),
                  'waybillNumber': waybill.text.trim(),
                  'waybillPhotoKey': slip.value,
                  if (video.value != null) 'packingVideoKey': video.value,
                  if (plate.text.trim().isNotEmpty) 'busPlate': plate.text.trim(),
                  if (driver.text.trim().isNotEmpty) 'driverPhone': driver.text.trim(),
                  if (agent.text.trim().isNotEmpty) 'agentPhone': agent.text.trim(),
                  if (collector.text.trim().isNotEmpty) 'collectorName': collector.text.trim(),
                  'etaDays': etaDays.value,
                });
                if (!context.mounted) return;
                busy.value = false;
                error.value = failure;
              }
            : null,
      ),
      ShipFormNote(error: error.value, missing: busy.value ? null : missing),
    ]);
  }
}

// ---------------------------------------------------------------- Meetup (seller)

/// At a meetup the handover code releases the money at once, so only the buyer may set one up.
class _SellerMeetupInfo extends StatelessWidget {
  const _SellerMeetupInfo({super.key, required this.agreementId, required this.buyerName, this.asStaff = false});
  final String agreementId, buyerName;
  /// Shop staff can't open the deal's chat, so they are pointed to the owner instead of a page that won't open.
  final bool asStaff;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KitCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const KitIconBox(PhosphorIconsFill.handshake),
              const Gap(12),
              Expanded(child: Text(tr.shipMeetupBuyerSets(buyerName), style: context.typo.titleSmall.copyWith(color: AppColors.grey1000))),
            ]),
            const Gap(10),
            Text(asStaff ? tr.shipMeetupWhatStaff : tr.shipMeetupWhat, key: const ValueKey('meetupWhatHappens'), style: context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.45)),
            KitRule(tr.shipMeetupStep1(buyerName), tone: KitTone.info),
            KitRule(tr.shipMeetupStep2, tone: KitTone.info),
            KitRule(tr.shipMeetupStep3, tone: KitTone.info),
          ]),
        ),
        const Gap(14),
        if (asStaff)
          KitBanner(key: const ValueKey('staffMeetupNote'), text: tr.staffMeetupBuyerSetsNote, tone: KitTone.info)
        else
          KitPrimaryButton(
            label: tr.shipMessageBuyer(buyerName),
            icon: PhosphorIconsBold.chatText,
            onPressed: () => AgreementChatRoute(id: agreementId).push(context),
          ),
      ]);
}

/// The courier costs more than the buyer paid for delivery (or they paid nothing): the seller pays the difference into
/// Cleer first, then books once it arrives. Cleer never books a courier on credit.
Future<void> paySellerCourier(BuildContext context, WidgetRef ref, String agreementId, CourierQuote q, double extra, {required bool buyerPaidSome}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(tr.shipPaySellerTitle),
      content: Text(buyerPaidSome ? tr.shipPaySellerBody(naira(extra)) : tr.shipPaySellerBodyAll(naira(extra))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(tr.cancel)),
        FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(tr.shipPaySellerConfirm(naira(extra)))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    final r = await ref.read(agreementDeliveryProvider(agreementId).notifier).run('requestSellerPayment', {'quoteToken': q.quoteToken});
    final id = (r['sellerPayment'] as Map?)?['id'];
    if (id is String && context.mounted) AgreementDetailsRoute(id: id).push(context);
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
  }
}

/// The seller's own courier payment: waiting to be paid (with the button to pay it), or paid and ready to book with.
class SellerPaymentCard extends StatelessWidget {
  const SellerPaymentCard({super.key, required this.payment, this.asStaff = false});
  final RiderPayment payment;
  /// The payment is the shop owner's: staff see where it stands, without a pay button for a deal they can't open.
  final bool asStaff;
  @override
  Widget build(BuildContext context) {
    final amount = naira(payment.amount);
    if (payment.paid) return KitBanner(text: asStaff ? tr.staffSellerPaymentPaid(amount) : tr.sellerPaymentPaid(amount), tone: KitTone.good);
    if (!payment.awaitingFunding) return const SizedBox.shrink();
    if (asStaff) return KitBanner(text: tr.staffSellerPaymentWaiting(amount), tone: KitTone.warn);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitBanner(text: tr.sellerPaymentWaiting(amount), tone: KitTone.warn),
      const Gap(8),
      FilledButton(onPressed: () => AgreementDetailsRoute(id: payment.id).push(context), child: Text(tr.sellerPaymentPay(amount))),
    ]);
  }
}

/// Booking when the buyer already paid for delivery: today's prices for the same route, marked by whether their
/// payment covers each one. Anything dearer needs the seller to pay the difference into Cleer first.
class _PaidCourierBooking extends HookConsumerWidget {
  const _PaidCourierBooking({required this.agreementId, required this.asStaff, required this.paid, required this.packing, required this.packingTile, required this.run});
  final String agreementId;
  final bool asStaff;
  final double paid;
  final List<String> packing;
  final Widget packingTile;
  final Future<String?> Function(String, Map<String, dynamic>) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quotes = useState<List<CourierQuote>?>(null);
    final loadedAt = useState<DateTime?>(null);
    final service = useState<String?>(null);
    final picked = useState<CourierQuote?>(null);
    final busy = useState(false);
    final error = useState<String?>(null);

    Future<void> load() async {
      busy.value = true;
      error.value = null;
      final r = await ref.read(deliveryRepositoryProvider).action(agreementId, 'paidCourierOptions', {});
      if (!context.mounted) return;
      busy.value = false;
      r.fold((m) {
        final list = ((m['quotes'] as List?) ?? []).map((q) => CourierQuote.fromJson(Map<String, dynamic>.from(q))).toList()
          ..sort((a, b) => a.total.compareTo(b.total));
        quotes.value = list;
        loadedAt.value = DateTime.now();
        service.value = [m['provider'], m['service']].whereType<String>().join(' · ');
        // The one the buyer chose if their payment still covers it, otherwise the cheapest that it covers.
        picked.value = list.where((q) => q.paidService && q.withinPaid).firstOrNull ?? list.where((q) => q.withinPaid).firstOrNull;
        if (list.isEmpty) error.value = tr.noCourierCoversThisRouteRight;
      }, (f) => error.value = failureText(f));
    }

    useEffect(() {
      Future.microtask(load);
      return null;
    }, const []);

    final list = quotes.value ?? const <CourierQuote>[];
    final priceChanged = list.isNotEmpty && !list.any((q) => q.paidService && q.withinPaid);
    final q = picked.value;
    // An extra amount the buyer was asked for under the earlier rule, and whether they have paid it.
    final topUp = ref.watch(agreementDeliveryProvider(agreementId)).value?.topUp;
    final sellerPayment = ref.watch(agreementDeliveryProvider(agreementId)).value?.sellerPayment;
    final sellerPaid = ref.watch(agreementDeliveryProvider(agreementId)).value?.sellerPaidUnused ?? 0.0;
    final extraPaid = (topUp != null && topUp.paid ? topUp.amount : 0.0) + sellerPaid;
    bool covered(CourierQuote o) => o.withinPaid || o.total - paid <= extraPaid;
    final missing = q == null ? (list.isEmpty ? null : tr.shipPickACourier) : packing.isEmpty ? tr.shipNeedsPackingPhoto : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitBanner(text: tr.shipBuyerPaidDelivery(naira(paid), service.value ?? tr.courier), tone: KitTone.good),
      if (quotes.value == null && busy.value) Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text(tr.shipCheckingPrices, textAlign: TextAlign.center)),
      if (priceChanged) ...[const Gap(8), KitBanner(text: tr.shipPriceWentUp, tone: KitTone.warn)],
      if (list.isNotEmpty) ...[
        const Gap(14),
        KitLabel(tr.shipChooseCourier),
        for (final o in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CourierQuoteTile(
              quote: o,
              note: o.withinPaid ? tr.shipCoveredByBuyer : covered(o) ? tr.topUpCoveredByExtra : asStaff ? tr.shipStaffMoreOwner(naira(o.total - paid)) : tr.shipMoreYouPay(naira(o.total - paid)),
              selected: q == o,
              onTap: busy.value ? null : () => picked.value = o,
            ),
          ),
      ],
      if (topUp != null && (topUp.awaitingFunding || topUp.paid)) ...[const Gap(4), DeliveryTopUpCard(payment: topUp, isSeller: true)],
      if (sellerPayment != null && !(ref.watch(agreementDeliveryProvider(agreementId)).value?.sellerPaymentUsed ?? false)) ...[const Gap(4), SellerPaymentCard(payment: sellerPayment, asStaff: asStaff)],
      if (q != null) ...[const Gap(12), packingTile],
      const Gap(14),
      // The delivery price was fixed for the buyer when they paid: when a courier now costs more, the seller pays the
      // difference into Cleer, or picks an option the buyer's payment covers (or another way to send it).
      if (quotes.value != null && list.isEmpty)
        KitPrimaryButton(label: tr.getPrices, busy: busy.value, onPressed: load)
      else
        KitPrimaryButton(
          label: q == null ? tr.shipPickACourier : tr.shipBookCourier(q.providerName),
          busy: busy.value,
          onPressed: q != null && missing == null
              ? () async {
                  if (loadedAt.value != null && DateTime.now().difference(loadedAt.value!) > const Duration(minutes: 29)) {
                    error.value = tr.pricesExpiredGetAgain;
                    await load();
                    return;
                  }
                  // Dearer than what is already paid in: the seller pays the difference first (staff can't).
                  if (!covered(q)) {
                    if (asStaff) { error.value = tr.shipStaffCannotPay; return; }
                    await paySellerCourier(context, ref, agreementId, q, q.total - paid - extraPaid, buyerPaidSome: true);
                    return;
                  }
                  busy.value = true;
                  error.value = null;
                  final failure = await run('bookCourier', {'quoteToken': q.quoteToken});
                  if (!context.mounted) return;
                  busy.value = false;
                  error.value = failure;
                }
              : null,
        ),
      ShipFormNote(error: error.value, missing: busy.value ? null : missing),
    ]);
  }
}

class _StatePicker extends StatelessWidget {
  const _StatePicker({super.key, required this.value, required this.onChanged, this.enabled = true});
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr.deliveryState),
        items: [for (final s in nigerianStates) DropdownMenuItem(value: s, child: Text(s))],
        onChanged: enabled ? onChanged : null,
      );
}


/// Where to take it: the buyer's (or their receiver's) address and phone, shown once paid when the seller carries it.
class BuyerAddressCard extends StatelessWidget {
  const BuyerAddressCard({super.key, required this.place});
  final Map<String, dynamic> place;

  @override
  Widget build(BuildContext context) {
    final lines = <String>[
      if ('${place['name'] ?? ''}'.isNotEmpty) '${place['name']}',
      if ('${place['address'] ?? ''}'.isNotEmpty) '${place['address']}',
      [place['city'], place['state'], place['postcode'], place['country']].whereType<String>().where((v) => v.isNotEmpty).join(', '),
      // Who the courier or rider asks for at the door, when it isn't the name above.
      if ('${place['contactName'] ?? ''}'.isNotEmpty && place['contactName'] != place['name']) tr.dlvContactName('${place['contactName']}'),
      [place['phone'], place['altPhone'], place['email']].whereType<String>().where((v) => v.isNotEmpty).join(' · '),
    ].where((l) => l.trim().isNotEmpty).toList();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.outline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.shipDeliverTo, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.grey600)),
        const Gap(4),
        SelectableText(lines.join('\n'), style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.grey1000)),
      ]),
    );
  }
}
