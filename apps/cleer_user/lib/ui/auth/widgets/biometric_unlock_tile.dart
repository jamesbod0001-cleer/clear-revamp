import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Opt-in shown on the Create Password step and in Profile → Security.
class BiometricUnlockTile extends ConsumerWidget {
  const BiometricUnlockTile({super.key, this.subtitle});
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(biometricEnabledProvider).value ?? false;
    return Material(
      color: context.color.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Dimens.radius.r12),
        side: BorderSide(color: context.color.outline),
      ),
      child: SwitchListTile.adaptive(
        value: enabled && !kIsWeb,
        activeTrackColor: AppColors.brandDeep,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        secondary: PhosphorIcon(PhosphorIconsDuotone.fingerprint, color: context.color.secondary, size: 24),
        title: Text(tr.unlockWithBiometrics, style: context.typo.titleSmall),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(kIsWeb ? tr.availableInTheCleerApp : (subtitle ?? tr.skipThePasswordNextTime), style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
        ),
        onChanged: kIsWeb ? null : (v) async {
          final svc = ref.read(biometricServiceProvider);
          if (v && !await svc.isAvailable()) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.biometricsArenTSetUpOn)));
            }
            return;
          }
          if (v && !await svc.unlock(reason: tr.confirmToTurnOnBiometricUnlock)) return;
          await svc.setEnabled(v);
          ref.invalidate(biometricEnabledProvider);
        },
      ),
    );
  }
}
