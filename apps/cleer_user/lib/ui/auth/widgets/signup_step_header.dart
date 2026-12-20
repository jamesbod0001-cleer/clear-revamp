import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Back arrow, "Step n of total" and a full-width segmented progress bar.
class SignupStepHeader extends StatelessWidget {
  const SignupStepHeader({super.key, required this.step, this.total = 4, this.onBack});

  final int step;
  final int total;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          // Back, the Cleer mark in the middle, and the step count (prototype v2).
          Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  AppBackButton(onPressed: onBack),
                  Text(tr.stepOf('$step', '$total'), style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                ],
              ),
              Assets.icons.cleerPrimaryLogo.svg(
                key: const Key('signup-logo'),
                height: 24,
                semanticsLabel: tr.cleer,
                colorFilter: const ColorFilter.mode(AppColors.secondary, BlendMode.srcIn),
              ),
            ],
          ),
          const Gap(10),
          Row(
            children: [
              for (var i = 1; i <= total; i++) ...[
                if (i > 1) const Gap(6),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    height: 3,
                    decoration: BoxDecoration(
                      color: i <= step ? AppColors.brandDeep : context.color.outline,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      );
}
