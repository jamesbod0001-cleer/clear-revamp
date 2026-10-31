import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class ProfileSettingsItem {
  const ProfileSettingsItem({
    required this.icon,
    required this.label,
    this.subtitle,
    required this.iconBg,
    required this.iconFg,
    this.onTap,
    this.trailing,
  });
  final PhosphorIconData icon;
  final String label;
  final String? subtitle;
  final Color iconBg;
  final Color iconFg;
  final VoidCallback? onTap;
  final Widget? trailing; // e.g. a Switch for biometrics
}

/// Titled white card of settings rows with tinted icon tiles.
class ProfileSettingsGroup extends StatelessWidget {
  const ProfileSettingsGroup({super.key, required this.title, required this.items});
  final String title;
  final List<ProfileSettingsItem> items;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: Text(title, style: context.typo.titleMedium)),
        const Gap(12),
        Material(
          color: context.color.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.color.outline)),
          child: Column(children: [
            for (final (i, it) in items.indexed)
              InkWell(
                onTap: it.onTap,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    border: i == 0 ? null : Border(top: BorderSide(color: context.color.grayComponent)),
                  ),
                  child: Row(children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: it.iconBg, borderRadius: BorderRadius.circular(10)),
                      child: Center(child: PhosphorIcon(it.icon, size: 18, color: it.iconFg)),
                    ),
                    const Gap(12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(it.label, style: context.typo.bodyMedium),
                        if (it.subtitle != null)
                          Text(it.subtitle!, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                      ]),
                    ),
                    it.trailing ??
                        PhosphorIcon(PhosphorIcons.caretRight(PhosphorIconsStyle.bold), size: 13, color: context.color.grey300),
                  ]),
                ),
              ),
          ]),
        ),
      ]);
}
