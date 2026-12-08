import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

const _ink = AppColors.grey1000, _muted = AppColors.grey600;

Widget _box({required Key key, required List<Widget> children}) => Container(
      key: key,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );

String _kg(num v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

/// While creating a deal for physical goods. A buyer sending funds prices courier delivery to their address and it
/// joins the total; a seller asking to be paid says where a courier collects from and how heavy the parcel is.
class CreateCourierTile extends ConsumerWidget {
  const CreateCourierTile({super.key, required this.isBuyer, required this.itemTotal, this.recipientPhone, this.dropoff, this.feeBearer});
  /// The buyer's address from the deal being made, and who pays its payment fee (buyer's tile only).
  final Map<String, dynamic>? dropoff;
  final String? feeBearer;
  final bool isBuyer;
  final double itemTotal;
  final String? recipientPhone;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(createCourierProvider);
    final me = ref.watch(userProfileProvider).value;
    final name = me == null ? null : '${me.firstName} ${me.lastName}'.trim();
    void set(CreateCourier? v) => ref.read(createCourierProvider.notifier).state = v;
    Future<void> choose() async {
      if (isBuyer) {
        final choice = await CustomBottomSheet.show<BuyDeliveryChoice>(
          context: context,
          child: BuyDeliverySheet(recipientPhone: recipientPhone, itemTotal: itemTotal, buyerName: name, buyerPhone: me?.phoneNumber, dropoff: dropoff, feeBearer: feeBearer),
        );
        if (choice != null) set(choice.quote == null ? null : CreateCourier(quote: choice.quote));
      } else {
        final offer = await CustomBottomSheet.show<Map<String, dynamic>>(context: context, child: OfferCourierSheet(sellerName: name, sellerPhone: me?.phoneNumber));
        if (offer != null) set(CreateCourier(offer: offer));
      }
    }

    final summary = chosen?.quote != null
        ? tr.createCourierChosen(chosen!.quote!.providerName, naira(chosen.quote!.total))
        : chosen?.offer != null
            ? tr.createCourierSellerOn('${chosen!.offer!['label'] ?? ''}', _kg(chosen.offer!['weightKg'] as num))
            : null;
    return _box(key: const ValueKey('create-courier'), children: [
      Text(tr.createCourierBuyerTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: _ink)),
      const Gap(4),
      Text(summary ?? (isBuyer ? (dropoff != null ? tr.createCourierBuyerHelpAddress : tr.createCourierBuyerHelp) : tr.offerCourierBody), style: const TextStyle(fontSize: 13, height: 1.35, color: _muted)),
      const Gap(10),
      Row(children: [
        Expanded(child: OutlinedButton(onPressed: choose, child: Text(summary == null ? (isBuyer ? tr.deliverySeePrices : tr.offerCourierButton) : (isBuyer ? tr.deliverySeePrices : tr.offerCourierChange)))),
        if (summary != null) ...[const Gap(8), TextButton(onPressed: () => set(null), child: Text(tr.createCourierRemove))],
      ]),
    ]);
  }
}

/// While a seller accepts a deal a buyer made for physical goods. If the buyer already chose a courier price, the
/// seller confirms the parcel it was worked out for or corrects the weight; otherwise they can offer courier.
class AcceptCourierTile extends ConsumerWidget {
  const AcceptCourierTile({super.key, required this.shortCode, this.deliveryFee, this.parcelKg});
  final String shortCode;
  final double? deliveryFee, parcelKg;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(acceptCourierProvider(shortCode));
    void set(AcceptCourier? v) => ref.read(acceptCourierProvider(shortCode).notifier).state = v;
    final me = ref.watch(userProfileProvider).value;
    if ((deliveryFee ?? 0) > 0) {
      Future<void> change() async {
        final c = TextEditingController();
        final kg = await showDialog<double>(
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
        if (kg != null) set(AcceptCourier(newWeightKg: kg));
      }

      final changed = state?.newWeightKg;
      return _box(key: const ValueKey('accept-courier'), children: [
        Text(tr.acceptParcelTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: _ink)),
        const Gap(4),
        Text(changed != null ? tr.acceptParcelChanged(_kg(changed)) : tr.acceptParcelBody(_kg(parcelKg ?? 0)), style: const TextStyle(fontSize: 13, height: 1.35, color: _muted)),
        const Gap(10),
        Row(children: [
          Expanded(child: changed == null && state?.confirmed != true
              ? FilledButton(onPressed: () => set(const AcceptCourier(confirmed: true)), child: Text(tr.acceptParcelYes))
              : OutlinedButton(onPressed: () => set(const AcceptCourier(confirmed: true)), child: Text(tr.acceptParcelYes))),
          const Gap(8),
          Expanded(child: OutlinedButton(onPressed: change, child: Text(tr.acceptParcelChange))),
        ]),
      ]);
    }
    final offer = state?.offer;
    return _box(key: const ValueKey('accept-courier'), children: [
      Text(tr.offerCourierTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: _ink)),
      const Gap(4),
      Text(offer == null ? tr.offerCourierBody : tr.createCourierSellerOn('${offer['label'] ?? ''}', _kg(offer['weightKg'] as num)), style: const TextStyle(fontSize: 13, height: 1.35, color: _muted)),
      const Gap(10),
      Row(children: [
        Expanded(child: OutlinedButton(
          onPressed: () async {
            final o = await CustomBottomSheet.show<Map<String, dynamic>>(context: context, child: OfferCourierSheet(sellerName: me == null ? null : '${me.firstName} ${me.lastName}'.trim(), sellerPhone: me?.phoneNumber));
            if (o != null) set(AcceptCourier(offer: o));
          },
          child: Text(offer == null ? tr.offerCourierButton : tr.offerCourierChange),
        )),
        if (offer != null) ...[const Gap(8), TextButton(onPressed: () => set(null), child: Text(tr.createCourierRemove))],
      ]),
    ]);
  }
}
