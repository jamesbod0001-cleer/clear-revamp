import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:async';

import 'package:cleer/ui/storefront/voice/ava_sheet.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// Home entry to "Find a product": tap the bar to type, or the mic to ask Ava, who opens over the home screen.
class FindProductBar extends StatelessWidget {
  const FindProductBar({super.key});

  /// Ava listens here, then Find a product opens with what she worked out.
  static Future<void> askAva(BuildContext context) async {
    final router = GoRouter.of(context);
    final r = await showAva(context, hasArea: () async {
      // Only a location the buyer already allowed counts: opening Ava never asks for it.
      try {
        final p = await Geolocator.checkPermission();
        return p == LocationPermission.always || p == LocationPermission.whileInUse;
      } catch (_) {
        return false;
      }
    });
    if (r == null) return;
    unawaited(router.push(const NearbyStorefrontsRoute().location, extra: r));
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Material(
          color: context.color.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppColors.border),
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
                    const PhosphorIcon(PhosphorIconsRegular.magnifyingGlass, size: 19, color: AppColors.brandDeep),
                    const Gap(10),
                    Expanded(
                      child: Text(
                        tr.nearbyProduct,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.typo.bodyMedium.copyWith(color: AppColors.grey500, fontSize: 14),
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
        message: tr.avaAsk,
        child: Material(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            key: const ValueKey('home-ava-mic'),
            onTap: () => askAva(context),
            child: const SizedBox(
              width: 48,
              height: 48,
              child: Center(child: PhosphorIcon(PhosphorIconsFill.microphone, size: 21, color: AppColors.secondary)),
            ),
          ),
        ),
      ),
    ],
  );
}
