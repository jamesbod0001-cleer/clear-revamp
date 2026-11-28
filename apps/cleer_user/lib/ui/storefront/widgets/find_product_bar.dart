import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// Home entry to "Find a product": tap the bar to type, or the mic to start speaking straight away.
class FindProductBar extends StatelessWidget {
  const FindProductBar({super.key});

  /// Passed as the route's extra by the mic, so a page reload or a shared link never starts the microphone.
  static const voiceExtra = 'voice';

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Material(
          color: context.color.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFFE6E8EB)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => const NearbyStorefrontsRoute().push(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    const PhosphorIcon(PhosphorIconsRegular.magnifyingGlass, size: 19, color: Color(0xFF365287)),
                    const Gap(10),
                    Expanded(
                      child: Text(
                        tr.nearbyProduct,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.typo.bodyMedium.copyWith(color: const Color(0xFF848784), fontSize: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      const Gap(8),
      Tooltip(
        message: tr.nearbyVoiceStart,
        child: Material(
          color: AppColors.secondary,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => context.push(const NearbyStorefrontsRoute().location, extra: voiceExtra),
            child: const SizedBox(
              width: 48,
              height: 48,
              child: Center(child: PhosphorIcon(PhosphorIconsFill.microphone, size: 21, color: Color(0xFF60E491))),
            ),
          ),
        ),
      ),
    ],
  );
}
