import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// Pill choice on delivery screens: light blue with a navy border and navy text when selected, white otherwise.
/// Navy is never a fill here, so the one mint button stays the only strong block on the step.
class DlvChip extends StatelessWidget {
  const DlvChip({super.key, required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.brandDeep : AppColors.grey800;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.brandTint : Colors.white,
        shape: StadiumBorder(side: BorderSide(color: selected ? AppColors.brandDeep : AppColors.outline, width: selected ? 1.5 : 1)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[PhosphorIcon(icon!, size: 12, color: fg), const Gap(5)],
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.2, color: fg)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Parcel size as people read it everywhere: "Small · up to 1 kg".
String parcelSizeLabel(String code) => switch (code) { 'S' => tr.shipSizeSmall, 'M' => tr.shipSizeMedium, 'L' => tr.shipSizeLarge, _ => tr.shipSizeExact };
