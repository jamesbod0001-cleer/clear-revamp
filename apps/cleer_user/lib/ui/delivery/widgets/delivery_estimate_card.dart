import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart' show nigerianStates;
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// While the buyer types their address, before anyone has accepted: what delivery usually costs from the seller's
/// state to theirs, a nudge when that is a big share of the item, and an optional "most I'll pay for delivery".
class DeliveryEstimateCard extends HookConsumerWidget {
  const DeliveryEstimateCard({super.key, required this.toState, required this.itemNgn, required this.onMaxChanged, this.initialMax});

  final String toState;
  final double itemNgn;
  final double? initialMax;
  final ValueChanged<double?> onMaxChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fromState = useState<String>(toState);
    final maxText = useTextEditingController(text: initialMax == null ? '' : initialMax!.round().toString());
    // A new delivery state means the seller is most likely there too, until the buyer says otherwise.
    useEffect(() {
      fromState.value = toState;
      return null;
    }, [toState]);
    final estimate = useMemoized(
      () => ref.read(deliveryRepositoryProvider).action('estimate', 'deliveryEstimate', {'fromState': fromState.value, 'toState': toState, 'itemNgn': itemNgn})
          .then((r) => r.getOrNull()?['estimate'] as Map<String, dynamic>?)
          .catchError((_) => null),
      [fromState.value, toState, itemNgn],
    );
    final snap = useFuture(estimate);
    final e = snap.data;

    return Container(
      key: const ValueKey('deliveryEstimate'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.blue100, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(tr.estSellerIn, style: const TextStyle(fontSize: 13, color: AppColors.grey800))),
          DropdownButton<String>(
            value: nigerianStates.contains(fromState.value) ? fromState.value : null,
            isDense: true,
            underline: const SizedBox.shrink(),
            items: [for (final s in nigerianStates) DropdownMenuItem(value: s, child: Text(s))],
            onChanged: (v) { if (v != null) fromState.value = v; },
          ),
        ]),
        const Gap(8),
        if (snap.connectionState != ConnectionState.done)
          Text(tr.estLoading, style: const TextStyle(fontSize: 13, color: AppColors.grey600))
        else if (e == null)
          Text(tr.estUnavailable, style: const TextStyle(fontSize: 13, color: AppColors.grey600))
        else ...[
          Text(tr.estRange(fromState.value, toState, naira((e['low'] as num).toDouble()), naira((e['high'] as num).toDouble())),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
          const Gap(2),
          Text(e['basis'] == 'recent' ? tr.estBasisRecent : tr.estBasisTypical, style: const TextStyle(fontSize: 12, color: AppColors.grey600)),
          if (e['heavy'] == true) ...[
            const Gap(8),
            Text(tr.estHeavy, key: const ValueKey('deliveryEstimateHeavy'), style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey800)),
          ],
        ],
        const Gap(12),
        TextField(
          key: const ValueKey('maxDeliveryFee'),
          controller: maxText,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: tr.estMaxLabel, helperText: tr.estMaxHelp, prefixText: '₦', isDense: true),
          onChanged: (v) {
            final n = double.tryParse(v);
            onMaxChanged(n != null && n > 0 ? n : null);
          },
        ),
      ]),
    );
  }
}
