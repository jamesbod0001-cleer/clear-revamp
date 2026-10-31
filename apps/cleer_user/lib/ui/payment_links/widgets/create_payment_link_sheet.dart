import 'package:cleer/ui/core/localization/tr.dart';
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
  const CreatePaymentLinkSheet({super.key});

  static Future<void> show(BuildContext context) => CustomBottomSheet.show(context: context, child: const CreatePaymentLinkSheet());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = useTextEditingController();
    final amount = useTextEditingController();
    final open = useState(false);
    final busy = useState(false);
    useListenable(title);
    useListenable(amount);
    final value = double.tryParse(amount.text.replaceAll(',', '')) ?? 0;
    final ok = title.text.trim().isNotEmpty && (open.value || value >= 100);

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.newPaymentLink, style: context.typo.headlineSmall),
      const Gap(4),
      Text(tr.shareItAnywhereBuyersPayInto, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
      const Gap(20),
      CustomTextFormField(labelText: tr.whatAreYouSelling, controller: title),
      const Gap(12),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        value: open.value,
        onChanged: (v) => open.value = v,
        title: Text(tr.letBuyerEnterTheAmount),
        subtitle: Text(tr.forServicesTipsOrDeposits),
      ),
      if (!open.value) ...[
        const Gap(8),
        CustomTextFormField(
          labelText: tr.pricecfb55,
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
                  final link = await ref.read(userPaymentLinksProvider.notifier).create(title: title.text.trim(), amount: open.value ? null : value);
                  if (!context.mounted) return;
                  context.pop();
                  PaymentLinkDetailRoute(linkId: link.id, $extra: link).push(context);
                } finally {
                  busy.value = false;
                }
              },
        child: Text(busy.value ? tr.creating : tr.createLink),
      ),
      const Gap(16),
    ]);
  }
}
