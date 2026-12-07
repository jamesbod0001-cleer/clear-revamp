import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/step_header.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class PayWithBankTransferStep extends HookConsumerWidget {
  const PayWithBankTransferStep({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(paymentOrchestratorViewModelProvider(agreementId));
    final viewModel = ref.read(
      paymentOrchestratorViewModelProvider(agreementId).notifier,
    );

    final generateVirtualAccountCommand = viewModel.generateVirtualAccount;
    useEffect(() {
      Future.microtask(() async {
        generateVirtualAccountCommand.clearErrors();
        await generateVirtualAccountCommand.runAsync();
      });

      void listener() {
        if (generateVirtualAccountCommand.errors.value != null) {
          debugPrint(
            "Command Error: ${generateVirtualAccountCommand.errors.value?.error}",
          );
        }
      }

      generateVirtualAccountCommand.errors.addListener(listener);

      return () =>
          generateVirtualAccountCommand.errors.removeListener(listener);
    }, []);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        // If didPop is true, the screen is already closing.
        if (didPop) return;
        viewModel.changePaymentMethod(); // Going back to change payment method
      },
      child: Column(
        children: [
          StepHeader(title: l10n.payWithBankTransfer),
          Gap(Dimens.spacing.sp24),
          if (viewModel.bankTransferNotSeenYet) ...[
            Container(
              key: const ValueKey('bankTransferNotSeenYet'),
              padding: EdgeInsets.all(Dimens.padding.p12),
              decoration: BoxDecoration(
                color: context.color.warningLight,
                borderRadius: .circular(Dimens.radius.r8),
              ),
              child: Text(
                l10n.bankTransferNotSeenYet,
                style: context.typo.bodyMedium.copyWith(
                  color: context.color.grey800,
                ),
              ),
            ),
            Gap(Dimens.spacing.sp16),
          ],
          ValueListenableBuilder<bool>(
            valueListenable: viewModel.generateVirtualAccount.isRunning,
            builder: (context, isRunning, _) {
              final virtualAccount = state.value!.ongoingVirtualAccount;
              final exact = naira(virtualAccount?.amount ?? 0);
              return Stack(
                children: [
                  Column(
                    children: [
                      // The bank must send this figure to the kobo: anything else is refunded and the buyer pays again.
                      if (virtualAccount != null) ...[
                        Container(
                          key: const ValueKey('payExactAmount'),
                          width: double.infinity,
                          padding: EdgeInsets.all(Dimens.padding.p12),
                          decoration: BoxDecoration(color: context.color.warningLight, borderRadius: .circular(Dimens.radius.r8)),
                          child: Text(
                            '${l10n.payExactAmount(exact)}\n${l10n.payBeforeTime(DateFormat('h:mm a, d MMM').format(virtualAccount.expiresAt.toLocal()))}',
                            style: context.typo.bodyMedium.copyWith(color: context.color.grey800),
                          ),
                        ),
                        Gap(Dimens.spacing.sp16),
                      ],
                      Container(
                        padding: .symmetric(
                          horizontal: Dimens.padding.p20,
                          vertical: Dimens.padding.p16,
                        ),
                        decoration: BoxDecoration(
                          color: context.color.infoLight,
                          borderRadius: .circular(Dimens.radius.r15),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: .spaceBetween,
                              spacing: Dimens.spacing.sp16,
                              children: [
                                Text(
                                  l10n.amount,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey800,
                                  ),
                                ),
                                Row(
                                  mainAxisSize: .min,
                                  children: [
                                    Text(
                                      exact,
                                      style: context.typo.labelMedium,
                                      textAlign: .end,
                                    ),
                                    Gap(Dimens.spacing.sp8),
                                    TextButton(
                                      key: const ValueKey('copyAmount'),
                                      style: TextButton.styleFrom(
                                        foregroundColor: context.color.blue700,
                                        padding: .symmetric(vertical: Dimens.padding.p4),
                                        tapTargetSize: .shrinkWrap,
                                        visualDensity: .compact,
                                        minimumSize: .zero,
                                      ),
                                      // Copied without commas, as banking apps expect it.
                                      onPressed: () => Clipboard.setData(ClipboardData(text: (virtualAccount?.amount ?? 0).toStringAsFixed(2))),
                                      child: Row(mainAxisSize: .min, children: [
                                        PhosphorIcon(PhosphorIconsFill.copySimple, size: Dimens.size.s16),
                                        Gap(Dimens.spacing.sp2),
                                        Text(l10n.copy, style: context.typo.labelSmall),
                                      ]),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            Gap(Dimens.spacing.sp20),
                            Row(
                              mainAxisAlignment: .spaceBetween,
                              spacing: Dimens.spacing.sp16,
                              children: [
                                Text(
                                  l10n.bankName,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey800,
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    virtualAccount?.bankName ?? '',
                                    style: context.typo.labelMedium,
                                    textAlign: .end,
                                    maxLines: 2,
                                    overflow: .ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            Gap(Dimens.spacing.sp20),
                            Row(
                              mainAxisAlignment: .spaceBetween,
                              spacing: Dimens.spacing.sp16,
                              children: [
                                Text(
                                  l10n.accountNumber,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey800,
                                  ),
                                ),
                                Row(
                                  mainAxisSize: .min,
                                  children: [
                                    Text(
                                      virtualAccount?.accountNumber ?? '',
                                      style: context.typo.labelMedium,
                                    ),
                                    Gap(Dimens.spacing.sp8),
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        foregroundColor: context.color.blue700,
                                        padding: .symmetric(
                                          vertical: Dimens.padding.p4,
                                        ),
                                        tapTargetSize: .shrinkWrap,
                                        visualDensity: .compact,
                                        minimumSize: .zero,
                                      ),
                                      onPressed: () async {
                                        await Clipboard.setData(
                                          ClipboardData(
                                            text:
                                                virtualAccount?.accountNumber ??
                                                '',
                                          ),
                                        );
                                      },
                                      child: Row(
                                        mainAxisSize: .min,
                                        children: [
                                          PhosphorIcon(
                                            PhosphorIconsFill.copySimple,
                                            // color: context.color.blue700,
                                            size: Dimens.size.s16,
                                          ),
                                          Gap(Dimens.spacing.sp2),
                                          Text(
                                            l10n.copy,
                                            style: context.typo.labelSmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Gap(Dimens.spacing.sp32),
                      PrimaryButton(
                        onPressed: () => viewModel.verifyTransaction(),
                        child: Text(
                          viewModel.bankTransferNotSeenYet
                              ? l10n.payCheckAgain
                              : l10n.iHaveSentTheMoney,
                        ),
                      ),
                    ],
                  ),
                  if (isRunning)
                    Positioned.fill(
                      child: Material(
                        color: context.color.background,
                        child: Center(child: CircularProgressIndicator(color: AppColors.secondary)),
                      ),
                    ),
                ],
              );
            },
          ),
          Gap(Dimens.spacing.sp54),
        ],
      ),
    );
  }
}
