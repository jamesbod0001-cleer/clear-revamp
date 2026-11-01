import 'package:cleer_ui/generated/assets.gen.dart' as ui_assets;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreements/state/agreements_state.dart';
import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/action_alerts/models/action_alert.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// A simple configuration class to hold the painted properties
class AlertUIProperties {
  final String title;
  final String subtitle;
  final Widget leading;
  final Color backgroundColor;
  final Color contentColor;
  final VoidCallback onTap;

  AlertUIProperties({
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.backgroundColor,
    required this.contentColor,
    required this.onTap,
  });
}

extension ActionAlertUIExtension on ActionAlert {
  /// Maps the sealed class data into pure UI configurations
  AlertUIProperties getUIProperties(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    final isCritical = severity == AlertSeverity.critical;
    final backgroundColor = isCritical
        ? context.color.errorLight
        : context.color.warningLight;
    final foregroundColor = isCritical
        ? context.color.error
        : context.color.warning;

    return switch (this) {
      ActiveDisputesAlert a => AlertUIProperties(
        title: l10n.activeDisputesCount(a.count),
        subtitle: l10n.tapToViewAndResolve,
        leading: ui_assets.Assets.images.errorFlag.image(
          height: Dimens.size.s32,
        ),
        backgroundColor: backgroundColor,
        contentColor: foregroundColor,
        onTap: () {
          ProviderScope.containerOf(context, listen: false)
              .read(agreementsViewModelProvider.notifier)
              .openWithFilter(OngoingAgreementFilter.disputed);
          AgreementsRoute().go(context);
        },
      ),

      VerifyNinAlert _ => AlertUIProperties(
        title: l10n.verifyYourNIN,
        subtitle: l10n.unlockHigherTransactionLimits,
        leading: PhosphorIcon(
          PhosphorIcons.identificationCard(.duotone),
          size: Dimens.size.s28,
          color: context.color.warning,
        ),
        backgroundColor: backgroundColor,
        contentColor: foregroundColor,
        onTap: () => VerifyIdentityRoute().push(context),
      ),

      AddEmailAlert _ => AlertUIProperties(
        title: l10n.addYourEmail,
        subtitle: l10n.requiredToFullySecureYourAccount,
        leading: PhosphorIcon(
          PhosphorIcons.mailbox(.duotone),
          size: Dimens.size.s28,
          color: context.color.warning,
        ),
        backgroundColor: backgroundColor,
        contentColor: foregroundColor,
        onTap: () => AddEmailRoute().push(context),
      ),

      VerifyEmailAlert _ => AlertUIProperties(
        title: l10n.verifyYourEmail,
        subtitle: l10n.verifyToKeepYourAccountActive,
        leading: PhosphorIcon(
          PhosphorIcons.mailbox(.duotone),
          size: Dimens.size.s28,
          color: context.color.warning,
        ),
        backgroundColor: backgroundColor,
        contentColor: foregroundColor,
        onTap: () => VerifyEmailRoute().push(context),
      ),
    };
  }
}
