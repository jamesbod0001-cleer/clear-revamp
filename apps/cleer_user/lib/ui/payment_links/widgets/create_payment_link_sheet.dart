import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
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
    useListenable(title);
    useListenable(amount);
    final value = double.tryParse(amount.text.replaceAll(',', '')) ?? 0;
    final ok = title.text.trim().length >= 3 && (open.value || (value.isFinite && value >= 100));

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
      if (!open.value) ...[
        const Gap(8),
        CustomTextFormField(
          labelText: monthlyRetainer.value ? tr.businessMonthlyPrice : tr.pricecfb55,
          controller: amount,
          textInputType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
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
                  );
                  if (!context.mounted) return;
                  context.pop();
                  PaymentLinkDetailRoute(linkId: link.id, $extra: link).push(context);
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
