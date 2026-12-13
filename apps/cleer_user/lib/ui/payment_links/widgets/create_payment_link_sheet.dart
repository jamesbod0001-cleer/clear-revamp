import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_guard_screens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class CreatePaymentLinkSheet extends HookConsumerWidget {
  const CreatePaymentLinkSheet({super.key, this.startAsMonthlyRetainer = false});

  final bool startAsMonthlyRetainer;

  static Future<void> show(
    BuildContext context, {
    bool startAsMonthlyRetainer = false,
  }) => CustomBottomSheet.show(
    context: context,
    child: CreatePaymentLinkSheet(startAsMonthlyRetainer: startAsMonthlyRetainer),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = useTextEditingController();
    final amount = useTextEditingController();
    final open = useState(false);
    final monthlyRetainer = useState(startAsMonthlyRetainer);
    final busy = useState(false);
    // Product or service decides how the buyer's money is protected. Until the seller picks, it follows the
    // "buyer enters the amount" switch, which is for services, tips or deposits.
    final pickedKind = useState<String?>(null);
    final kind = monthlyRetainer.value ? 'service_work' : pickedKind.value ?? (open.value ? 'service_work' : 'physical_goods');
    final courier = useState(false);
    final pickup = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final pickupReady = useState(false);
    final weight = useTextEditingController();
    useListenable(weight);
    useListenable(title);
    useListenable(amount);
    final value = double.tryParse(amount.text.replaceAll(',', '')) ?? 0;
    final kg = double.tryParse(weight.text);
    // Courier needs a fixed price for goods, where to collect from and the packed weight.
    final canCourier = !open.value && !monthlyRetainer.value && kind == 'physical_goods';
    final courierOk = !courier.value || !canCourier || (pickupReady.value && kg != null && kg >= 0.1 && kg <= 50);
    final ok = title.text.trim().length >= 3 && (open.value || (value.isFinite && value >= 100)) && courierOk;

    return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.newPaymentLink, style: context.typo.headlineSmall),
      const Gap(4),
      Text(tr.shareItAnywhereBuyersPayInto, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
      const Gap(20),
      CustomTextFormField(labelText: tr.whatAreYouSelling, controller: title),
      const Gap(12),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        value: open.value,
        onChanged: busy.value || monthlyRetainer.value ? null : (v) => open.value = v,
        title: Text(tr.letBuyerEnterTheAmount),
        subtitle: Text(tr.forServicesTipsOrDeposits),
      ),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        value: monthlyRetainer.value,
        onChanged: busy.value ? null : (value) {
          monthlyRetainer.value = value;
          if (value) open.value = false;
        },
        title: Text(tr.businessMonthlyRetainer),
        subtitle: Text(tr.businessRetainerSellerHelp),
      ),
      const Gap(8),
      Text(tr.paymentLinkKindQuestion, style: context.typo.labelMedium),
      const Gap(6),
      SegmentedButton<String>(
        key: const ValueKey('payment-link-kind'),
        segments: [
          ButtonSegment(value: 'physical_goods', label: Text(tr.product)),
          ButtonSegment(value: 'service_work', label: Text(tr.service)),
        ],
        selected: {kind},
        onSelectionChanged: busy.value || monthlyRetainer.value ? null : (v) => pickedKind.value = v.first,
      ),
      const Gap(4),
      Text(kind == 'physical_goods' ? tr.paymentLinkKindProductHelp : tr.paymentLinkKindServiceHelp, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
      if (!open.value) ...[
        const Gap(8),
        CustomTextFormField(
          labelText: monthlyRetainer.value ? tr.businessMonthlyPrice : tr.pricecfb55,
          controller: amount,
          textInputType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
      ],
      if (canCourier) ...[
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: courier.value,
          onChanged: busy.value ? null : (v) => courier.value = v,
          title: Text(tr.linkCourierToggle),
          subtitle: Text(tr.linkCourierHelp),
        ),
        if (courier.value) ...[
          Text(tr.offerCourierSheetHelp, style: context.typo.bodySmall),
          const Gap(8),
          DeliveryAddressForm(key: pickup, nameLabel: tr.shopPickupName, onChanged: () => pickupReady.value = pickup.currentState?.place != null),
          TextField(
            controller: weight,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: InputDecoration(labelText: tr.listingWeightKg, helperText: tr.listingWeightHelp),
          ),
        ],
      ],
      const Gap(20),
      FilledButton(
        onPressed: !ok || busy.value
            ? null
            : () async {
                busy.value = true;
                try {
                  final link = await ref.read(userPaymentLinksProvider.notifier).create(
                    title: title.text.trim(),
                    amount: open.value ? null : value,
                    monthlyRetainer: monthlyRetainer.value,
                    category: kind,
                    courier: courier.value && canCourier ? {'pickup': pickup.currentState!.place, 'weightKg': kg} : null,
                  );
                  if (!context.mounted) return;
                  final nav = Navigator.of(context, rootNavigator: true);
                  context.pop();
                  PaymentLinkDetailRoute(linkId: link.id, $extra: link).push(context);
                  // Guard-1: a new link's pay code opens once the seller passes the checks.
                  if (link.guardState != null && !link.payCodeIsOpen) {
                    // After the detail page is built, so the checks sit on top of it.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      nav.push(MaterialPageRoute<void>(builder: (_) => TurnOnPayCodeScreen(linkId: link.id)));
                    });
                  }
                } catch (error) {
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(failureText(error))),
                  );
                } finally {
                  if (context.mounted) busy.value = false;
                }
              },
        child: Text(busy.value ? tr.creating : tr.createLink),
      ),
      const Gap(16),
    ]));
  }
}
