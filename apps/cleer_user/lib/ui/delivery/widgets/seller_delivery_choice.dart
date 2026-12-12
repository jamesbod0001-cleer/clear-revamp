import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:cleer/ui/delivery/widgets/delivery_chip.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show pickAndUploadPhotos;
import 'package:cleer/ui/delivery/widgets/mark_as_shipped_view.dart' show CourierQuoteTile;
import 'package:cleer/ui/delivery/widgets/parcel_sizes.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart' show savedPickupProvider;
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart' show Agreement, CleerRules;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The seller chooses how a buyer's goods reach them, before the buyer pays: a courier price to the buyer's address
/// (which the seller never sees, only [area]), a carrier price they got themselves for a parcel going abroad, or
/// delivering it themselves. Returns true once a choice is saved on the deal.
///
/// [deal] is the deal's money before delivery: with it, the sheet shows what the buyer will pay and what the seller
/// receives for the choice being made, before it is saved.
Future<bool> chooseDeliveryAsSeller(BuildContext context, WidgetRef ref, {required String agreementId, String? area, bool abroad = false, PaymentBreakdown? deal}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final done = await CustomBottomSheet.show<bool>(
    context: context,
    child: SellerDeliveryChoiceSheet(agreementId: agreementId, area: area, abroad: abroad, deal: deal),
  );
  if (done == true) container.invalidate(agreementDetailsProvider(agreementId));
  return done == true;
}

/// Kinds of goods the seller can declare for a parcel going abroad. Carriers refuse batteries, liquids and perfume,
/// food, cash and jewellery, and goods Nigeria bans from export; the server refuses them too.
const _abroadCategories = <(String, String)>[
  ('clothing', 'Clothing and fabric'), ('shoes_bags', 'Shoes and bags'), ('documents', 'Documents and books'),
  ('crafts', 'Art and crafts'), ('electronics', 'Electronics without batteries'), ('other', 'Something else'),
];

class SellerDeliveryChoiceSheet extends HookConsumerWidget {
  const SellerDeliveryChoiceSheet({super.key, required this.agreementId, this.area, this.abroad = false, this.deal});
  final String agreementId;
  final PaymentBreakdown? deal;
  final String? area;
  final bool abroad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(userProfileProvider).value;
    final saved = ref.watch(savedPickupProvider).value;
    final useSaved = useState(true);
    final pickupForm = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final pickupReady = useState(false);
    final size = useState<(String, double, List<double>)>(parcelSizes.first);
    final quotes = useState<List<CourierQuote>?>(null);
    final picked = useState<CourierQuote?>(null);
    final noCourier = useState<String?>(null);
    final busy = useState(false);
    final error = useState<String?>(null);
    final manualOpen = useState(false);
    // From the price check: prices above the buyer's maximum can't be chosen, and the most the seller may charge for
    // their own rider (signed by the server).
    final overMax = useState<Set<String>>({});
    final buyerMax = useState<double?>(null);
    final riderCap = useState<double?>(null);
    final riderCapToken = useState<String?>(null);
    final riderFee = useTextEditingController();
    // The two ways to send it, side by side: a courier, or the seller themselves.
    final self = useState(false);
    useListenable(riderFee);
    final fromSaved = saved != null && useSaved.value;
    final pickupOk = fromSaved || pickupReady.value;

    Map<String, dynamic> parcelPayload() => {
          if (fromSaved) 'useSaved': true else 'pickup': pickupForm.currentState!.place,
          'weightKg': size.value.$2,
          'dimensions': {'length': size.value.$3[0], 'width': size.value.$3[1], 'height': size.value.$3[2]},
        };

    Future<void> seePrices() async {
      busy.value = true;
      error.value = null;
      final r = await ref.read(deliveryRepositoryProvider).action(agreementId, 'sellerQuotes', parcelPayload());
      if (!context.mounted) return;
      busy.value = false;
      r.fold((m) {
        final list = ((m['quotes'] as List?) ?? []).map((q) => CourierQuote.fromJson(Map<String, dynamic>.from(q))).toList()..sort((a, b) => a.total.compareTo(b.total));
        overMax.value = {for (final q in (m['quotes'] as List?) ?? const []) if ((q as Map)['overBuyerMax'] == true) '${q['quoteToken']}'};
        buyerMax.value = (m['buyerMaxFee'] as num?)?.toDouble();
        riderCap.value = (m['riderFeeCap'] as num?)?.toDouble();
        riderCapToken.value = m['riderCapToken'] as String?;
        quotes.value = list;
        picked.value = list.where((q) => !overMax.value.contains(q.quoteToken)).firstOrNull;
        noCourier.value = m['noCourier'] as String?;
        if (list.isEmpty && abroad) manualOpen.value = true;
      }, (f) => error.value = failureText(f));
    }

    Future<void> save(Map<String, dynamic> payload) async {
      busy.value = true;
      error.value = null;
      final r = await ref.read(deliveryRepositoryProvider).action(agreementId, 'sellerChooseDelivery', payload);
      if (!context.mounted) return;
      busy.value = false;
      r.fold((_) => Navigator.pop(context, true), (f) => error.value = failureText(f));
    }

    final list = quotes.value ?? const <CourierQuote>[];
    final fee = double.tryParse(riderFee.text) ?? 0;
    final feeTooHigh = riderCap.value != null && fee > riderCap.value!;
    final hint = context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.4);
    // The deal with this delivery price added: what the buyer pays and what reaches the seller.
    Widget totals(double delivery, {bool ownRider = false}) => deal == null ? const SizedBox.shrink() : Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: PaymentBreakdownCard(
            breakdown: PaymentBreakdown.of(item: deal!.item, delivery: delivery, feeBearer: deal!.feeBearerCode, feeWaived: deal!.feeWaived),
            viewerIsBuyer: false, deliveryToSeller: ownRider),
        );
    return SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.sdcTitle, style: context.typo.titleLarge),
        if (area != null && area!.isNotEmpty) ...[const Gap(4), Text(tr.sdcDeliveringTo(area!), style: context.typo.titleSmall)],
        const Gap(12),
        // Two equal choices. A parcel going abroad always travels with a carrier, so there is nothing to choose.
        if (!abroad) ...[
          KitSegments<bool>(
            key: const ValueKey('sdcMode'),
            items: [(false, tr.sdcModeCourier, PhosphorIconsBold.truck), (true, tr.sdcSelf, PhosphorIconsBold.moped)],
            value: self.value,
            onChanged: (v) { self.value = v; error.value = null; },
          ),
          const Gap(14),
        ],
        // Kept in the tree while hidden, so a pickup address already typed is not lost when switching back.
        Offstage(
          offstage: self.value,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr.sdcPickup, style: context.typo.titleSmall),
            const Gap(8),
            if (saved != null) ...[
              KitChips(children: [
                DlvChip(label: tr.useSavedPickup, selected: useSaved.value, onTap: () { useSaved.value = true; quotes.value = null; }),
                DlvChip(label: tr.useNewPickup, selected: !useSaved.value, onTap: () { useSaved.value = false; quotes.value = null; }),
              ]),
              if (fromSaved) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(saved, style: context.typo.bodyMedium)),
            ],
            Offstage(
              offstage: fromSaved,
              child: DeliveryAddressForm(
                key: pickupForm,
                nameLabel: tr.shopPickupName,
                initialName: me == null ? null : '${me.firstName} ${me.lastName}'.trim(),
                initialPhone: me?.phoneNumber,
                onChanged: () { pickupReady.value = pickupForm.currentState?.place != null; quotes.value = null; },
              ),
            ),
            const Gap(8),
            Text(tr.sdcParcelSize, style: context.typo.titleSmall),
            const Gap(8),
            KitChips(children: [
              for (final s in parcelSizes)
                DlvChip(label: parcelSizeLabel(s.$1), selected: size.value.$1 == s.$1, onTap: () { size.value = s; quotes.value = null; }),
            ]),
            const Gap(10),
            Text(tr.sdcAddressHidden, style: hint),
            const Gap(14),
            if (quotes.value == null)
              KitPrimaryButton(label: tr.sdcSeePrices, busy: busy.value, onPressed: pickupOk && !busy.value ? seePrices : null)
            else ...[
              if (buyerMax.value != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(tr.sdcBuyerMax(naira(buyerMax.value!)), style: hint)),
              for (final q in list) ...[
                if (overMax.value.contains(q.quoteToken))
                  Opacity(opacity: 0.45, child: IgnorePointer(child: CourierQuoteTile(quote: q, selected: false, onTap: () {})))
                else
                  CourierQuoteTile(quote: q, selected: identical(picked.value, q), onTap: () => picked.value = q),
                const Gap(8),
              ],
              if (list.isEmpty && noCourier.value != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(noCourier.value!, style: context.typo.bodyMedium)),
              if (picked.value != null) ...[
                Text(tr.sdcPriceHeld, style: hint),
                const Gap(10),
                totals(picked.value!.total),
                KitPrimaryButton(
                  label: tr.sdcUseCourier(naira(picked.value!.total)),
                  busy: busy.value,
                  onPressed: busy.value ? null : () => save({...parcelPayload(), 'quoteToken': picked.value!.quoteToken}),
                ),
              ],
            ],
            if (abroad) ...[
              const Gap(12),
              if (!manualOpen.value)
                TextButton(onPressed: pickupOk ? () => manualOpen.value = true : null, child: Text(tr.sdcManualTitle))
              else
                _ManualCarrierPrice(busy: busy.value, totals: totals, onSave: (manual) => save({...parcelPayload(), 'manual': manual})),
            ],
          ]),
        ),
        // Delivering it themselves, optionally with a fee for their own rider that the buyer pays (once prices were
        // checked, so the fee is never dearer than the cheapest courier).
        if (self.value && !abroad) ...[
          Text(tr.sdcSelfSub, style: hint),
          const Gap(12),
          TextField(
            key: const ValueKey('ownRiderFee'),
            controller: riderFee,
            enabled: riderCapToken.value != null && !busy.value,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: tr.sdcRiderFee,
              helperText: riderCapToken.value == null ? tr.sdcRiderFeeAfterPrices : tr.sdcRiderFeeHelp(naira(riderCap.value ?? 0)),
              helperMaxLines: 2,
              prefixText: '₦',
              isDense: true,
            ),
          ),
          const Gap(14),
          totals(feeTooHigh ? 0 : fee, ownRider: true),
          KitPrimaryButton(
            key: const ValueKey('sellerSelf'),
            label: fee > 0 ? tr.sdcSelfWithFee(naira(fee)) : tr.sdcSelf,
            busy: busy.value,
            onPressed: busy.value || feeTooHigh ? null : () => save({'self': true, if (fee > 0) 'riderFee': fee, if (fee > 0) 'riderCapToken': riderCapToken.value}),
          ),
        ],
        if (error.value != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error.value!, style: context.typo.bodySmall.copyWith(color: AppColors.error))),
        const Gap(16),
      ]),
    );
  }
}

/// A DHL, UPS or FedEx price the seller got for a parcel going abroad, with a screenshot of it, what is in the parcel
/// for customs, and their word that it may be exported. The buyer sees it marked as entered by the seller.
class _ManualCarrierPrice extends HookConsumerWidget {
  const _ManualCarrierPrice({required this.busy, required this.onSave, required this.totals});
  final bool busy;
  final Widget Function(double delivery) totals;
  final ValueChanged<Map<String, dynamic>> onSave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final carrier = useState('DHL');
    final price = useTextEditingController(), days = useTextEditingController(), contents = useTextEditingController(), quantity = useTextEditingController(text: '1');
    final category = useState<String?>(null);
    final exportOk = useState(false);
    final evidence = useState<String?>(null);
    final uploading = useState(false);
    for (final c in [price, days, contents, quantity]) {
      useListenable(c);
    }
    final p = double.tryParse(price.text.replaceAll(',', '')), d = int.tryParse(days.text), n = int.tryParse(quantity.text);
    final ready = p != null && p >= 5000 && d != null && d >= 1 && d <= 30 && n != null && n >= 1 && contents.text.trim().length >= 3 && category.value != null && exportOk.value && evidence.value != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(tr.sdcManualTitle, style: context.typo.titleSmall),
      const Gap(4),
      Text(tr.sdcManualHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.4)),
      const Gap(8),
      KitChips(children: [
        for (final c in const ['DHL', 'UPS', 'FEDEX']) DlvChip(label: c == 'FEDEX' ? 'FedEx' : c, selected: carrier.value == c, onTap: () => carrier.value = c),
      ]),
      const Gap(8),
      TextField(controller: price, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]'))], decoration: InputDecoration(labelText: tr.sdcPrice)),
      const Gap(8),
      TextField(controller: days, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(labelText: tr.sdcDays)),
      const Gap(8),
      TextField(controller: contents, decoration: InputDecoration(labelText: tr.sdcContents)),
      const Gap(8),
      DropdownButtonFormField<String>(
        initialValue: category.value,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr.sdcCategory),
        items: [for (final c in _abroadCategories) DropdownMenuItem(value: c.$1, child: Text(c.$2))],
        onChanged: (v) => category.value = v,
      ),
      const Gap(4),
      Text(tr.sdcNotAllowed, style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.4)),
      const Gap(8),
      TextField(controller: quantity, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(labelText: tr.sdcQuantity)),
      const Gap(8),
      KitProofTile(
        icon: Icons.receipt_long_outlined,
        title: evidence.value == null ? tr.sdcScreenshot : tr.sdcScreenshotAdded,
        subtitle: tr.sdcScreenshotHelp,
        done: evidence.value != null,
        busy: uploading.value,
        onTap: () async {
          uploading.value = true;
          try {
            final k = await pickAndUploadPhotos(context, ref, scope: 'carrier-quote', max: 1);
            if (k != null && k.isNotEmpty) evidence.value = k.first;
          } finally {
            if (context.mounted) uploading.value = false;
          }
        },
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: exportOk.value,
        onChanged: (v) => exportOk.value = v == true,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(tr.sdcExportTick, style: context.typo.bodySmall),
      ),
      const Gap(8),
      if (p != null && p > 0) totals(p),
      // Abroad-9-Seller: what happens after this price, so the seller knows when the money reaches them.
      const AbroadPaidSteps(),
      const Gap(12),
      KitPrimaryButton(
        label: tr.sdcSaveManual,
        busy: busy,
        onPressed: ready && !busy
            ? () => onSave({
                  'carrier': carrier.value, 'priceNgn': p, 'etaDays': d, 'evidenceKey': evidence.value, 'exportAllowed': true,
                  'contents': {'description': contents.text.trim(), 'category': category.value, 'quantity': n},
                })
            : null,
      ),
    ]);
  }
}

/// The buyer adds or changes where their goods go before paying. Returns true once saved. A change clears any price
/// the seller picked for the old address; the seller picks again and the buyer reviews the new total.
Future<bool> setBuyerDeliveryAddress(BuildContext context, WidgetRef ref, Agreement agreement) async {
  final id = agreement.id;
  if (id == null) return false;
  // The page behind the sheet can be rebuilt while it is open, which ends the page's own ref: refresh through the
  // app's provider container instead.
  final container = ProviderScope.containerOf(context, listen: false);
  final done = await CustomBottomSheet.show<bool>(context: context, child: _BuyerAddressSheet(agreementId: id, abroad: agreement.shippedAbroad));
  if (done == true) container.invalidate(agreementDetailsProvider(id));
  return done == true;
}

class _BuyerAddressSheet extends HookConsumerWidget {
  const _BuyerAddressSheet({required this.agreementId, required this.abroad});
  final String agreementId;
  final bool abroad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(userProfileProvider).value;
    final nigeria = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final overseas = useMemoized(GlobalKey<AbroadAddressFormState>.new);
    final ready = useState(false);
    final busy = useState(false);
    final error = useState<String?>(null);
    PlaceSource? form() => abroad ? overseas.currentState : nigeria.currentState;
    return SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(abroad ? tr.whereAbroadTitle : tr.whereDeliverTitle, style: context.typo.titleLarge),
        const Gap(6),
        Text(abroad ? tr.abroadAddrOnlyAfterPay : tr.addressOnlyForPricing, key: const ValueKey('address-privacy-note'), style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.4)),
        const Gap(12),
        if (abroad)
          AbroadAddressForm(key: overseas, onChanged: () => ready.value = form()?.place != null)
        else
          DeliveryAddressForm(
            key: nigeria,
            askSecondPhone: true,
            initialName: me == null ? null : '${me.firstName} ${me.lastName}'.trim(),
            initialPhone: me?.phoneNumber,
            onChanged: () => ready.value = form()?.place != null,
          ),
        const Gap(12),
        KitPrimaryButton(
          // Abroad (Addr-*): saving sends it to the seller to price the DHL, UPS or FedEx shipping.
          label: abroad ? tr.abroadAddrAskPrice : tr.bdaSave,
          busy: busy.value,
          onPressed: ready.value && !busy.value
              ? () async {
                  busy.value = true;
                  error.value = null;
                  final r = await ref.read(deliveryRepositoryProvider).action(agreementId, 'setDropoff', {'dropoff': form()!.place});
                  if (!context.mounted) return;
                  busy.value = false;
                  r.fold((_) => Navigator.pop(context, true), (f) => error.value = failureText(f));
                }
              : null,
        ),
        if (error.value != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error.value!, style: context.typo.bodySmall.copyWith(color: AppColors.error))),
        const Gap(16),
      ]),
    );
  }
}

/// Abroad-9-Seller "When you're paid": the four steps after a seller prices shipping abroad.
class AbroadPaidSteps extends StatelessWidget {
  const AbroadPaidSteps();

  @override
  Widget build(BuildContext context) {
    final steps = [
      (tr.sdcPaid1Title, tr.sdcPaid1Body),
      (tr.sdcPaid2Title, tr.sdcPaid2Body),
      (tr.sdcPaid3Title, tr.sdcPaid3Body),
      (tr.sdcPaid4Title(CleerRules.internationalInspection.inHours), tr.sdcPaid4Body),
    ];
    return Column(key: const ValueKey('abroad-paid-steps'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.sdcWhenPaid, style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
      for (final (i, st) in steps.indexed)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
              child: Text('${i + 1}', style: context.typo.labelSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.blue800)),
            ),
            const Gap(10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(st.$1, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                Text(st.$2, style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.grey700)),
              ]),
            ),
          ]),
        ),
    ]);
  }
}
