import 'package:cleer/ui/core/format/span.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// v6 · goods step on Send / Request: marks the item perishable (2h inspection window).
class PerishableToggleTile extends StatelessWidget {
  const PerishableToggleTile({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => onChanged(!value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
        child: Row(children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(10)),
            child: PhosphorIcon(PhosphorIconsBold.orangeSlice, size: 18, color: AppColors.warning),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.perishableItem, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            SizedBox(height: 1),
            Text(tr.perishableSub(spanWords(CleerRules.inspectionCodePerishable), spanWords(CleerRules.inspectionPerishable)),
                style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.grey600)),
          ])),
          const SizedBox(width: 8),
          Switch.adaptive(value: value, onChanged: onChanged, activeTrackColor: AppColors.brandDeep),
        ]),
      ),
    );
  }
}
