// import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
// import 'package:cleer_ui/themes/dimensions.dart';
// import 'package:cleer_ui/themes/theme_utils.dart';
// import 'package:flutter/material.dart';
// import 'package:gap/gap.dart';
// import 'package:cleer_ui/icons/cleer_icons.dart';
//
// class OfflineWarningBanner extends StatelessWidget { // Changed to StatelessWidget
//   const OfflineWarningBanner({
//     super.key,
//     required this.isDisconnected, // Pass the state in
//     this.margin,
//   });
//
//   final bool isDisconnected;
//   final EdgeInsets? margin;
//
//   @override
//   Widget build(BuildContext context) {
//     return AnimatedSwitcher(
//       duration: const Duration(milliseconds: 300),
//       switchInCurve: Curves.easeInOut,
//       switchOutCurve: Curves.easeInOut,
//       child: isDisconnected
//           ? Container(
//         key: const ValueKey('offline_banner'), // Key for AnimatedSwitcher
//         decoration: BoxDecoration(
//           color: context.color.warningLight,
//           borderRadius: BorderRadius.circular(Dimens.radius.r8),
//         ),
//         margin: margin ?? EdgeInsets.only(bottom: Dimens.padding.p20),
//         padding: EdgeInsets.symmetric(
//           horizontal: Dimens.padding.p12,
//           vertical: Dimens.padding.p8,
//         ),
//         child: Row(
//           children: [
//             PhosphorIcon(
//               PhosphorIconsBold.cloudSlash,
//               size: Dimens.size.s16,
//               color: context.color.warning,
//             ),
//             Gap(Dimens.spacing.sp6),
//             Expanded( // Added Expanded to prevent overflow
//               child: Text(
//                 UiLocalizations.of(context)!.youAreOfflineCheckYourInternetConnection,
//                 style: context.typo.bodyMedium.copyWith(
//                   color: context.color.warning,
//                 ),
//               ),
//             ),
//           ],
//         ),
//       )
//           : const SizedBox.shrink(),
//     );
//   }
// }

import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

class OfflineWarningBanner extends StatelessWidget {
  const OfflineWarningBanner({
    super.key,
    required this.isDisconnected,
    this.isFullWidth = false,
    this.margin,
  });

  final bool isDisconnected;
  final bool isFullWidth;
  final EdgeInsets? margin;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        switchInCurve: Curves.easeInOut,
        switchOutCurve: Curves.easeInOut,
        child: isDisconnected
            ? GestureDetector(
                onTap: () => showOfflineWhatWorks(context),
                child: Container(
                key: const ValueKey('offline_banner'),
                width: double.infinity,
                decoration: BoxDecoration(
                  color: context.color.warningLight,
                  borderRadius: isFullWidth
                      ? BorderRadius.zero
                      : BorderRadius.circular(Dimens.radius.r8),
                ),
                margin: isFullWidth
                    ? EdgeInsets.zero
                    : (margin ?? EdgeInsets.only(bottom: Dimens.padding.p20)),
                padding: EdgeInsets.symmetric(
                  horizontal: Dimens.padding.p16,
                  vertical: Dimens.padding.p10,
                ),
                child: Row(
                  children: [
                    PhosphorIcon(
                      PhosphorIconsBold.cloudSlash,
                      size: Dimens.size.s16,
                      color: context.color.warning,
                    ),
                    Gap(Dimens.spacing.sp8),
                    Expanded(
                      child: Text(
                        UiLocalizations.of(
                          context,
                        )!.youAreOfflineCheckYourInternetConnection,
                        style: context.typo.bodyMedium.copyWith(
                          color: context.color.warning,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

/// Tap on the offline banner: what each main screen shows with no connection (prototype wording).
Future<void> showOfflineWhatWorks(BuildContext context) {
  final l10n = UiLocalizations.of(context)!;
  Widget screen(String name, String line) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(line, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
        ]),
      );
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l10n.offlineWhatStillWorks, style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey800)),
          const SizedBox(height: 16),
          screen(l10n.offlineScreenHome, l10n.offlineLineHome),
          screen(l10n.offlineScreenSendFunds, l10n.offlineLineSendFunds),
          screen(l10n.offlineScreenAgreements, l10n.offlineLineAgreements),
          screen(l10n.offlineScreenAgreementDetail, l10n.offlineLineAgreementDetail),
          screen(l10n.offlineScreenProfile, l10n.offlineLineProfile),
        ]),
      ),
    ),
  );
}
