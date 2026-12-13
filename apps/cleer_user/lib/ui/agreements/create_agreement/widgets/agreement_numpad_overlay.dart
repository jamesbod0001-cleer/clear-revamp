import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class AgreementNumpadOverlay extends HookWidget {
  const AgreementNumpadOverlay({
    super.key,
    required this.initialAmount,
    required this.type,
    required this.onSubmitted,
    this.isAutomaticallyOpened = false,
  });

  final String initialAmount;
  final AgreementType type;
  final Function(String) onSubmitted;

  final bool isAutomaticallyOpened;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final amountText = useState(initialAmount.isEmpty ? '0' : initialAmount);
    final double minimumAmount = CleerRules.minDealAmount.toDouble();

    void handleTap(String char) {
      amountText.value = NumpadLogic.handleTap(char, amountText.value);
    }

    void handleBackspace() {
      amountText.value = NumpadLogic.handleBackspace(amountText.value);
    }

    useEffect(() {
      if (!context.isMobile) {
        context.pop();
      }
      return null;
    }, [context.isMobile]);

    return PopScope(
      canPop: !isAutomaticallyOpened,
      onPopInvokedWithResult: (didPop, result) {
        // If didPop is true, the screen is already closing.
        if (didPop) return;

        if (kIsWeb) {
          context.pop();
        }
        HomeRoute().go(context);
      },
      child: Scaffold(
        backgroundColor: AppColors.surfaceMuted,
        body: Column(
          children: [
            const SafeArea(bottom: false, child: AppOfflineBanner(isFullWidth: true)),
            Expanded(
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: Dimens.of(context).edgeInsetsScreenHorizontal,
                  child: Column(
                    crossAxisAlignment: .center,
                    children: [
                      Gap(Dimens.spacing.sp20),
                      Row(
                        children: [
                          const SizedBox(width: 40),
                          Expanded(
                            child: Text(
                              type.isSend ? tr.paySomeoneTitle : tr.requestPaymentTitle,
                              textAlign: .center,
                              style: context.typo.titleMedium.copyWith(color: AppColors.secondary),
                            ),
                          ),
                          SizedBox(
                            width: 40,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              onPressed: () {
                                if (isAutomaticallyOpened) {
                                  if (kIsWeb) {
                                    context.pop();
                                  }
                                  HomeRoute().go(context);
                                } else {
                                  context.pop();
                                }
                              },
                              icon: const PhosphorIcon(PhosphorIconsBold.x, color: AppColors.grey700),
                            ),
                          ),
                        ],
                      ),
                      Gap(Dimens.spacing.sp32),
                      Text(l10n.enterAmountToSecure, style: context.typo.bodyMedium.copyWith(color: AppColors.grey700)),
                      Gap(Dimens.spacing.sp12),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${l10n.nairaSign}${NumpadLogic.formatAmount(amountText.value)}',
                          style: context.typo.displayMedium.copyWith(
                            color: amountText.value == '0' ? AppColors.grey600 : AppColors.secondary,
                          ),
                        ),
                      ),
                      Gap(Dimens.spacing.sp8),
                      Text(
                        tr.minimumAmountLine(naira(minimumAmount)),
                        style: context.typo.bodySmall.copyWith(color: AppColors.grey700),
                      ),
                      Gap(Dimens.spacing.sp24),
                      Expanded(child: _NumpadGrid(onTap: handleTap, onBackspace: handleBackspace)),
                      Gap(Dimens.spacing.sp24),
                      PrimaryButton(
                        onPressed:
                            (amountText.value.isNotEmpty
                                    ? double.parse(amountText.value)
                                    : 0.0) >=
                                minimumAmount
                            ? () {
                                String finalValue = amountText.value;
                                if (finalValue.endsWith('.')) {
                                  finalValue = finalValue.substring(
                                    0,
                                    finalValue.length - 1,
                                  );
                                }
                                onSubmitted.call(finalValue);
                                context.pop();
                              }
                            : null,
                        child: Text(l10n.next),
                      ),
                      Gap(Dimens.spacing.sp20),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AgreementNumpad extends HookWidget {
  const AgreementNumpad({
    super.key,
    required this.initialAmount,
    required this.type,
    required this.onChanged,
  });

  final String initialAmount;
  final AgreementType type;
  final Function(String) onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    final showNumpad = useState(false);

    final amountText = useState(initialAmount.isEmpty ? '0' : initialAmount);
    final double minimumAmount = CleerRules.minDealAmount.toDouble();

    void handleTap(String char) {
      amountText.value = NumpadLogic.handleTap(char, amountText.value);
    }

    void handleBackspace() {
      amountText.value = NumpadLogic.handleBackspace(amountText.value);
    }

    useEffect(() {
      amountText.value = initialAmount.isEmpty ? '0' : initialAmount;
      return null;
    }, [initialAmount]);

    useEffect(() {
      if ((amountText.value.isNotEmpty
              ? double.parse(amountText.value)
              : 0.0) >=
          minimumAmount) {
        String finalValue = amountText.value;
        if (finalValue.endsWith('.')) {
          finalValue = finalValue.substring(0, finalValue.length - 1);
        }
        onChanged.call(finalValue);
      }
      return null;
    }, [amountText.value]);

    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        Container(
          padding: .all(Dimens.padding.p20),
          decoration: BoxDecoration(
            color: context.color.grayComponent,
            borderRadius: .circular(Dimens.radius.r8),
          ),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            children: [
              Text(
                l10n.amountLabel,
                style: context.typo.bodySmall.copyWith(
                  color: context.color.grey600,
                ),
              ),
              Gap(Dimens.spacing.sp8),
              RichText(
                text: TextSpan(
                  style: context.typo.headlineLarge.copyWith(
                    color: context.color.grey500,
                  ),
                  children: [
                    TextSpan(text: l10n.nairaSign),
                    TextSpan(text: ' '),
                    TextSpan(text: NumpadLogic.formatAmount(amountText.value)),
                  ],
                ),
              ),
            ],
          ),
        ),
        Gap(Dimens.spacing.sp12),
        AnimatedSwitcher(
          duration: Duration(milliseconds: 300),
          switchInCurve: Curves.easeInOut,
          switchOutCurve: Curves.easeInOut,
          child: showNumpad.value
              ? Material(
                  color: context.color.background,
                  borderRadius: .circular(Dimens.radius.r8),
                  child: Padding(
                    padding: EdgeInsets.all(Dimens.padding.p8),
                    child: _NumpadGrid(
                      onTap: handleTap,
                      onBackspace: handleBackspace,
                    ),
                  ),
                )
              : InkWell(
                  onTap: () => showNumpad.value = true,
                  child: Material(
                    borderRadius: .circular(Dimens.radius.r8),
                    color: context.color.green150,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: Dimens.padding.p8,
                        vertical: Dimens.padding.p4,
                      ),
                      child: Row(
                        mainAxisSize: .min,
                        children: [
                          PhosphorIcon(
                            PhosphorIconsDuotone.numpad,
                            color: context.color.green900,
                            size: Dimens.size.s16,
                          ),
                          Gap(Dimens.spacing.sp6),
                          Text(
                            l10n.showNumpad,
                            style: context.typo.bodyMedium.copyWith(
                              fontWeight: AppFontWeights.regular,
                              color: context.color.green900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _NumpadGrid extends StatelessWidget {
  const _NumpadGrid({required this.onTap, required this.onBackspace});

  final ValueChanged<String> onTap;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    final List<String> keys = [
      '1',
      '2',
      '3',
      '4',
      '5',
      '6',
      '7',
      '8',
      '9',
      '.',
      '0',
      '<',
    ];

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {

        // Use the actual height of the container to calculate the aspect ratio.
        // We have 4 rows of keys.
        // Width of one item is (maxWidth / 3)
        // Height of one item should be (maxHeight / 4) to fill the height exactly.
        // childAspectRatio = width / height
        final double calculatedRatioForMobile =
            (constraints.maxWidth / 3) / (constraints.maxHeight / 4);

        return GridView.builder(
          clipBehavior: Clip.none,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            childAspectRatio: context.isMobile ? calculatedRatioForMobile : 1.8,
            crossAxisSpacing: Dimens.spacing.sp20,
            mainAxisSpacing: 0,
          ),
          itemCount: keys.length,
          itemBuilder: (BuildContext context, int index) {
            final key = keys[index];

            return Material(
              clipBehavior: Clip.antiAlias,
              color: context.color.transparent,
              child: InkWell(
                onTap: key == '<' ? onBackspace : () => onTap(key),
                borderRadius: BorderRadius.circular(Dimens.radius.r8),
                child: Center(
                  child: key == '<'
                      ? PhosphorIcon(PhosphorIconsRegular.backspace, size: 28, color: context.color.secondary)
                      : Text(key, style: context.typo.headlineMedium.copyWith(color: context.color.secondary)),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class NumpadLogic {
  static String handleTap(
    String char,
    String currentText, {
    int maxDigits = 9,
  }) {
    if (char == '.') {
      if (currentText.contains('.')) return currentText;
      if (currentText.isEmpty) return '0.';
      return currentText + char;
    }

    if (char == '0' && currentText == '0') return currentText;

    if (currentText == '0' && char != '.') return char;

    // Limit to 2 decimal places
    if (currentText.contains('.')) {
      final parts = currentText.split('.');
      if (parts.length > 1 && parts[1].length >= 2) {
        return currentText;
      }
    }

    // Overall length limit (excluding formatting)
    if (currentText.replaceAll('.', '').length < maxDigits) {
      return currentText + char;
    }

    return currentText;
  }

  static String handleBackspace(String currentText) {
    if (currentText.isEmpty || currentText == '0') return '0';
    final newText = currentText.substring(0, currentText.length - 1);
    return newText.isEmpty ? '0' : newText;
  }

  static String formatAmount(String rawAmount) {
    if (rawAmount.isEmpty || rawAmount == '0') return '0';

    try {
      // Handle decimal part separately to preserve trailing zeros
      if (rawAmount.contains('.')) {
        final parts = rawAmount.split('.');
        final integerPart = parts[0];
        final decimalPart = parts.length > 1 ? parts[1] : '';

        final formattedInteger = NumberFormat(
          '#,###',
        ).format(integerPart.isEmpty ? 0 : int.parse(integerPart));

        return '$formattedInteger.$decimalPart';
      }

      return NumberFormat('#,###').format(double.parse(rawAmount));
    } catch (e) {
      return rawAmount;
    }
  }
}
