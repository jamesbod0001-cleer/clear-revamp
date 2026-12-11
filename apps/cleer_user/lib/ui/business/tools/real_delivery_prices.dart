// Business tools → Delivery prices for signed-in sellers: live courier prices from the seller's pickup address to
// any area, before there is an order. Same look as the prototype's tool screen; nothing is booked or saved.
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer/ui/delivery/widgets/parcel_sizes.dart';
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart' show savedPickupProvider;
import 'package:cleer_api/cleer_api.dart' show deliveryRepositoryProvider;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/ui/core/localization/tr.dart';

Map<String, String> get _sizeNames => {'S': tr.rtSizeSmall, 'M': tr.rtSizeMedium, 'L': tr.rtSizeLarge};

String _eta(num? h) {
  if (h == null) return tr.rtEtaUnknown;
  if (h <= 24) return tr.rtEtaSameNext;
  if (h <= 48) return tr.rtEta1to2;
  return tr.rtEtaDays((h / 24).ceil());
}

class RealDeliveryPricesScreen extends HookConsumerWidget {
  const RealDeliveryPricesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedPickupProvider);
    final editingPickup = useState(false);
    final pickupForm = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final pickupReady = useState(false);
    final savingPickup = useState(false);
    final area = useTextEditingController();
    final state = useState<String?>(null);
    final size = useState(0);
    final value = useTextEditingController();
    final busy = useState(false);
    final error = useState<String?>(null);
    final result = useState<Map<String, dynamic>?>(null);
    useListenable(area);
    useListenable(value);

    final itemNgn = double.tryParse(value.text.replaceAll(',', ''));
    final hasPickup = saved.value != null && !editingPickup.value;
    // The button always answers: it uses a typed pickup that wasn't saved yet, and otherwise says what is missing.
    String? missing() {
      if (!hasPickup && pickupForm.currentState?.place == null) return tr.rtNeedPickup;
      if (area.text.trim().length < 8) return tr.rtNeedArea;
      if (state.value == null) return tr.rtNeedState;
      if (itemNgn == null || itemNgn < 100) return tr.rtNeedWorth;
      return null;
    }

    void inputChanged() {
      result.value = null;
      error.value = null;
    }

    Future<void> savePickup() async {
      final place = pickupForm.currentState?.place;
      if (savingPickup.value) return;
      if (place == null) {
        say(context, tr.rtPickupFillAll);
        return;
      }
      savingPickup.value = true;
      final r = await ref.read(deliveryRepositoryProvider).action('-', 'myPickup', {'pickup': place});
      if (!context.mounted) return;
      savingPickup.value = false;
      final failure = r.exceptionOrNull();
      if (failure != null) {
        say(context, failureText(failure));
        return;
      }
      ref.invalidate(savedPickupProvider);
      editingPickup.value = false;
      inputChanged();
    }

    Future<void> check() async {
      if (busy.value) return;
      final why = missing();
      if (why != null) {
        result.value = null;
        error.value = why;
        return;
      }
      final typedPickup = hasPickup ? null : pickupForm.currentState?.place;
      busy.value = true;
      error.value = null;
      result.value = null;
      final (_, kg, dims) = parcelSizes[size.value];
      final r = await ref.read(deliveryRepositoryProvider).action('-', 'priceCheck', {
        'pickup': ?typedPickup,
        'dropoff': {'address': '${area.text.trim()}, ${state.value}', 'state': state.value},
        'weightKg': kg,
        'dimensions': {'length': dims[0], 'width': dims[1], 'height': dims[2]},
        'itemNgn': itemNgn,
      });
      if (!context.mounted) return;
      busy.value = false;
      final failure = r.exceptionOrNull();
      if (failure != null) {
        error.value = failureText(failure);
      } else {
        result.value = r.getOrNull();
      }
    }

    final quotes = [for (final q in (result.value?['quotes'] as List? ?? const [])) Map<String, dynamic>.from(q as Map)];
    final cheapest = quotes.isEmpty ? null : quotes.reduce((a, b) => (a['price'] as num) <= (b['price'] as num) ? a : b);

    return PScreen(
      title: tr.rtPricesTitle,
      children: [
        Text(tr.seeWhatCouriersChargeFromYour, style: pt(14, c: PC.slate, h: 1.5)),
        // From
        Text(tr.from, style: pt(13, w: w6, c: PC.navy)),
        if (saved.isLoading && !saved.hasValue)
          PNote(tone: PTone.grey, spin: true, body: tr.rtPickupLoading)
        else if (hasPickup)
          PBox(
            child: Row(children: [
              const PhosphorIcon(PhosphorIconsBold.storefront, size: 20, color: PC.navy),
              const SizedBox(width: 12),
              Expanded(child: Text(saved.value!, style: pt(14, h: 1.4))),
              TextButton(key: const ValueKey('price-change-pickup'), onPressed: () => editingPickup.value = true, child: Text(tr.change)),
            ]),
          )
        else ...[
          Text(saved.value == null ? tr.rtPickupAddHelp : tr.rtPickupNewHelp,
              style: pt(13, c: PC.slate, h: 1.45)),
          DeliveryAddressForm(key: pickupForm, nameLabel: tr.rtPickupNameLabel, onChanged: () => pickupReady.value = pickupForm.currentState?.place != null),
          Row(children: [
            if (saved.value != null)
              PBtn(tr.cancel, kind: PBtnKind.outline, onTap: () => editingPickup.value = false),
            if (saved.value != null) const SizedBox(width: 10),
            PBtn(tr.rtPickupSave, key: const ValueKey('price-save-pickup'), kind: PBtnKind.mint, spin: savingPickup.value, onTap: savePickup),
          ]),
        ],
        // To
        Text(tr.to, style: pt(13, w: w6, c: PC.navy)),
        TextField(
          key: const ValueKey('price-area'),
          controller: area,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => inputChanged(),
          decoration: InputDecoration(labelText: tr.rtBuyerAreaLabel, hintText: tr.rtBuyerAreaHint),
        ),
        DropdownButtonFormField<String>(
          key: const ValueKey('price-state'),
          initialValue: state.value,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'State'),
          items: [for (final s in nigerianStates) DropdownMenuItem(value: s, child: Text(s))],
          onChanged: (v) {
            state.value = v;
            inputChanged();
          },
        ),
        // Parcel
        Text(tr.sdcParcelSize, style: pt(13, w: w6, c: PC.navy)),
        PPills(
          labels: [for (final s in parcelSizes) _sizeNames[s.$1]!],
          index: size.value,
          onPick: (i) {
            size.value = i;
            inputChanged();
          },
        ),
        TextField(
          key: const ValueKey('price-value'),
          controller: value,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
          onChanged: (_) => inputChanged(),
          decoration: InputDecoration(labelText: tr.rtItemPriceLabel, helperText: tr.rtItemPriceHelp),
        ),
        Row(children: [PBtn(tr.rtSeePrices, key: const ValueKey('price-check'), icon: PhosphorIconsBold.truck, kind: PBtnKind.mint, spin: busy.value, onTap: check)]),
        if (error.value != null) PNote(tone: PTone.red, body: error.value),
        if (result.value != null && quotes.isEmpty)
          const PNote(
            tone: PTone.grey,
            icon: PhosphorIconsFill.info,
            title: tr.rtNoPricesTitle,
            body: tr.rtNoPricesBody,
          ),
        for (final q in quotes)
          PBox(
            border: q == cheapest ? PC.green : PC.line,
            borderWidth: q == cheapest ? 2 : 1,
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: PC.soft, borderRadius: BorderRadius.circular(12)),
                child: const Center(child: PhosphorIcon(PhosphorIconsBold.truck, size: 20, color: PC.navy)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text('${q['providerName'] ?? q['provider']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(14, w: w6))),
                    if (q == cheapest) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: PC.mint, borderRadius: BorderRadius.circular(20)),
                        child: Text(tr.shipCheapest, style: pt(11, w: w7, c: PC.greenInk)),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 3),
                  Text([if ('${q['serviceName'] ?? ''}'.isNotEmpty) '${q['serviceName']}', _eta(q['etaHours'] as num?)].join(' · '), style: pt(12, c: PC.mute)),
                ]),
              ),
              const SizedBox(width: 8),
              Text(naira(q['price'] as num), style: pt(15, w: w7, c: PC.navy)),
            ]),
          ),
        if (quotes.isNotEmpty)
          Text(tr.whatTheBuyerWouldPayFor,
              style: pt(12, c: PC.mute, h: 1.45)),
      ],
    );
  }
}
