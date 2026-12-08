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

const _sizeNames = {'S': 'Small · up to 1 kg', 'M': 'Medium · up to 3.5 kg', 'L': 'Large · up to 8 kg'};

String _eta(num? h) {
  if (h == null) return 'Time not given';
  if (h <= 24) return 'Same or next day';
  if (h <= 48) return '1–2 days';
  return '${(h / 24).ceil()} days';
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
      if (!hasPickup && pickupForm.currentState?.place == null) return 'Add the address couriers collect from first.';
      if (area.text.trim().length < 8) return 'Type the buyer’s street and area.';
      if (state.value == null) return 'Choose the buyer’s state.';
      if (itemNgn == null || itemNgn < 100) return 'Enter what the item is worth, from ₦100.';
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
        say(context, 'Fill in the name, street, landmark, state and phone for your pickup.');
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
      title: 'Delivery prices',
      children: [
        Text('See what couriers charge from your pickup to your buyer’s area, before you agree a price.', style: pt(14, c: PC.slate, h: 1.5)),
        // From
        Text('From', style: pt(13, w: w6, c: PC.navy)),
        if (saved.isLoading && !saved.hasValue)
          const PNote(tone: PTone.grey, spin: true, body: 'Loading your pickup address…')
        else if (hasPickup)
          PBox(
            child: Row(children: [
              const PhosphorIcon(PhosphorIconsBold.storefront, size: 20, color: PC.navy),
              const SizedBox(width: 12),
              Expanded(child: Text(saved.value!, style: pt(14, h: 1.4))),
              TextButton(key: const ValueKey('price-change-pickup'), onPressed: () => editingPickup.value = true, child: const Text('Change')),
            ]),
          )
        else ...[
          Text(saved.value == null ? 'Add the address couriers collect from. It’s saved for your orders and never shown to buyers.' : 'Your new pickup address. It replaces the saved one.',
              style: pt(13, c: PC.slate, h: 1.45)),
          DeliveryAddressForm(key: pickupForm, nameLabel: 'Business or contact name', onChanged: () => pickupReady.value = pickupForm.currentState?.place != null),
          Row(children: [
            if (saved.value != null)
              PBtn('Cancel', kind: PBtnKind.outline, onTap: () => editingPickup.value = false),
            if (saved.value != null) const SizedBox(width: 10),
            PBtn('Save pickup address', key: const ValueKey('price-save-pickup'), kind: PBtnKind.mint, spin: savingPickup.value, onTap: savePickup),
          ]),
        ],
        // To
        Text('To', style: pt(13, w: w6, c: PC.navy)),
        TextField(
          key: const ValueKey('price-area'),
          controller: area,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => inputChanged(),
          decoration: const InputDecoration(labelText: 'Buyer’s street and area', hintText: 'e.g. Admiralty Way, Lekki Phase 1'),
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
        Text('Parcel size', style: pt(13, w: w6, c: PC.navy)),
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
          decoration: const InputDecoration(labelText: 'Item price (₦)', helperText: 'Some couriers price cover by what the item is worth.'),
        ),
        Row(children: [PBtn('See courier prices', key: const ValueKey('price-check'), icon: PhosphorIconsBold.truck, kind: PBtnKind.mint, spin: busy.value, onTap: check)]),
        if (error.value != null) PNote(tone: PTone.red, body: error.value),
        if (result.value != null && quotes.isEmpty)
          const PNote(
            tone: PTone.grey,
            icon: PhosphorIconsFill.info,
            title: 'No courier prices right now',
            body: 'Couriers didn’t return a price for this route. Try again soon, or deliver it yourself, by bus or by meeting up.',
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
                        child: Text('Cheapest', style: pt(11, w: w7, c: PC.greenInk)),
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
          Text('What the buyer would pay for delivery today. Prices can change by the time you ship, so the order shows the price again before the buyer pays.',
              style: pt(12, c: PC.mute, h: 1.45)),
      ],
    );
  }
}
