import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Gap 13 — rules start neutral (not ✕), turn green when met, plus a strength meter.
class PasswordValidationChecklist extends HookWidget {
  const PasswordValidationChecklist({super.key, required this.passwordController, this.isPasswordValid});

  final TextEditingController passwordController;
  final ValueChanged<bool>? isPasswordValid;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    useListenable(passwordController);
    final p = passwordController.text;
    final rules = <(String, bool)>[
      (l10n.atLeast8Characters, p.length >= 8),
      (l10n.atLeast1Uppercase, p.contains(RegExp(r'[A-Z]'))),
      (l10n.atLeast1Lowercase, p.contains(RegExp(r'[a-z]'))),
      (l10n.atLeast1Number, p.contains(RegExp(r'[0-9]'))),
    ];
    final met = rules.where((r) => r.$2).length;
    final allMet = met == rules.length;
    useEffect(() {
      Future.microtask(() => isPasswordValid?.call(allMet));
      return null;
    }, [allMet]);

    final (label, color) = switch (p.isEmpty ? 0 : met) {
      0 => (tr.useAMixOfLettersAnd, context.color.grey500),
      1 => (tr.weakPassword, context.color.error),
      2 => (tr.fairPassword, AppColors.amberStrong),
      3 => (tr.goodPassword, context.color.green700),
      _ => (tr.strongPassword, context.color.success),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          spacing: 4,
          children: List.generate(
            4,
            (i) => Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 4,
                decoration: BoxDecoration(
                  color: p.isNotEmpty && i < met ? color : context.color.outline,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ),
        Gap(Dimens.spacing.sp6),
        Text(label, style: context.typo.bodySmall.copyWith(color: color, fontWeight: FontWeight.w600)),
        Gap(Dimens.spacing.sp12),
        for (var i = 0; i < rules.length; i += 2)
          Padding(
            padding: EdgeInsets.only(bottom: i + 2 < rules.length ? 8 : 0),
            child: Row(children: [
              Expanded(child: _Rule(label: rules[i].$1, isMet: rules[i].$2)),
              if (i + 1 < rules.length) Expanded(child: _Rule(label: rules[i + 1].$1, isMet: rules[i + 1].$2)),
            ]),
          ),
      ],
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({required this.label, required this.isMet});
  final String label;
  final bool isMet;

  @override
  Widget build(BuildContext context) => Row(children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 150),
          child: PhosphorIcon(
            isMet ? PhosphorIcons.checkCircle(PhosphorIconsStyle.fill) : PhosphorIcons.circle(),
            key: ValueKey(isMet),
            size: Dimens.size.s16,
            color: isMet ? context.color.green850 : context.color.grey300,
          ),
        ),
        Gap(Dimens.spacing.sp6),
        Flexible(
          child: Text(label,
              overflow: TextOverflow.ellipsis,
              style: context.typo.bodyMedium.copyWith(color: isMet ? context.color.grey1000 : context.color.grey600)),
        ),
      ]);
}
