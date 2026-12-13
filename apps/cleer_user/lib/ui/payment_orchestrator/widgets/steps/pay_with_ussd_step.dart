import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/ui/core/extensions/error_ui_extensions.dart';
import 'package:cleer_core/models/bank/bank.dart';
import 'package:cleer_core/models/agreement/agreement.dart';
import 'package:cleer/ui/core/extensions/string_extensions.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/bottom_sheets/bank_picker_bottom_sheet.dart';
import 'package:cleer_ui/widgets/custom_text_form_field.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/step_header.dart';
import 'package:command_it/command_it.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_problems/pay_help_screens.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart';

class PayWithUSSDStep extends HookConsumerWidget {
  const PayWithUSSDStep({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(paymentOrchestratorViewModelProvider(agreementId));
    final viewModel = ref.read(
      paymentOrchestratorViewModelProvider(agreementId).notifier,
    );

    final selectedBank = state.value?.selectedUSSDBank;
    final bankController = useTextEditingController(
      text: selectedBank?.name ?? '',
    );

    if (selectedBank != null && bankController.text != selectedBank.name) {
      bankController.text = selectedBank.name;
    }

    final ussdCommand = viewModel.generateUSSDCode;
    useEffect(() {
      void listener() {
        if (ussdCommand.errors.value != null) {
          debugPrint("Command Error: ${ussdCommand.errors.value?.error}");
        }
      }

      ussdCommand.errors.addListener(listener);
      return () => ussdCommand.errors.removeListener(listener);
    }, [ussdCommand]);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        // If didPop is true, the screen is already closing.
        if (didPop) return;
        viewModel.changePaymentMethod(); // Going back to change payment method
      },
      child: Column(
        children: [
          StepHeader(title: l10n.payWithUSSD),
          Gap(Dimens.spacing.sp40),
          CustomTextFormField(
            controller: bankController,
            labelText: l10n.selectBank,
            readOnly: true,
            onTap: () => _showBankPickerBottomSheet(context, viewModel),
            suffixIcon: IconButton(
              onPressed: () => _showBankPickerBottomSheet(context, viewModel),
              icon: PhosphorIcon(
                PhosphorIconsRegular.caretDown,
                color: AppColors.brandDeep,
              ),
            ),
          ),
          Gap(Dimens.spacing.sp24),
          ValueListenableBuilder<bool>(
            valueListenable: viewModel.generateUSSDCode.isRunning,
            builder: (context, isRunning, _) {
              if (isRunning) {
                return SizedBox(
                  height: Dimens.size.s100,
                  child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
                );
              }
              return ValueListenableBuilder<CommandResult<Bank?, String>>(
                valueListenable: viewModel.generateUSSDCode.results,
                builder: (BuildContext context, result, Widget? child) {
                  if (result.isRunning) {
                    return SizedBox(
                      height: Dimens.size.s100,
                      child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
                    );
                  }

                  // 2. Check if the execution failed or if there is no data
                  if (result.hasError || !result.hasData) {
                    return SizedBox.shrink();
                  }
                  final ussd = result.data?.extractUssd;
                  if (ussd == null || ussd.isEmpty) {
                    return SizedBox.shrink();
                  }
                  return Column(
                    children: [
                      Container(
                        padding: .symmetric(
                          horizontal: Dimens.padding.p20,
                          vertical: Dimens.padding.p16,
                        ),
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: AppColors.brandTint,
                          borderRadius: .circular(Dimens.radius.r15),
                        ),
                        child: Column(
                          mainAxisSize: .min,
                          children: [
                            Text(
                              l10n.dial,
                              style: context.typo.bodyMedium.copyWith(
                                fontWeight: AppFontWeights.regular,
                                color: AppColors.cFF2F2F2F.withValues(alpha: .75),
                              ),
                            ),
                            Gap(Dimens.spacing.sp12),
                            FittedBox(
                              child: Row(
                                mainAxisSize: .min,
                                children: [
                                  GestureDetector(
                                    onTap: () async {
                                      await Clipboard.setData(
                                        ClipboardData(text: ussd),
                                      );
                                    },
                                    child: Text(
                                      ussd,
                                      style: context.typo.headlineSmall
                                          .copyWith(
                                            color: AppColors.brandDeep,
                                            decoration: .underline,
                                            decorationStyle: .dotted,
                                            decorationColor:
                                                AppColors.brandDeep,
                                            decorationThickness: 1.5,
                                          ),
                                    ),
                                  ),
                                  Gap(Dimens.spacing.sp12),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.brandDeep,
                                      padding: .symmetric(
                                        vertical: Dimens.padding.p4,
                                      ),
                                      tapTargetSize: .shrinkWrap,
                                      visualDensity: .compact,
                                      minimumSize: .zero,
                                    ),
                                    onPressed: () async {
                                      await Clipboard.setData(
                                        ClipboardData(text: ussd),
                                      );
                                    },
                                    child: Row(
                                      mainAxisSize: .min,
                                      children: [
                                        PhosphorIcon(
                                          PhosphorIconsFill.copySimple,
                                          size: Dimens.size.s16,
                                        ),
                                        Gap(Dimens.spacing.sp4),
                                        Text(
                                          l10n.copy,
                                          style: context.typo.bodyMedium,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Gap(Dimens.spacing.sp32),
                      PrimaryButton(
                        onPressed: () => viewModel.verifyTransaction(),
                        child: Text(l10n.iHaveCompletedTheUSSDPayment),
                      ),
                      // The session closed before they finished (Edge-USSD-Timeout).
                      TextButton(
                        key: const Key('ussd-ran-out'),
                        onPressed: state.value == null ? null : () => openUssdTimeout(context, viewModel, state.value!.agreement, ussd, state.value?.selectedUSSDBank?.name),
                        child: Text(tr.buyUssdRanOut),
                      ),
                    ],
                  );
                },
              );
            },
          ),
          Gap(Dimens.spacing.sp54),
        ],
      ),
    );
  }

  void _showBankPickerBottomSheet(
    BuildContext context,
    PaymentOrchestratorViewModel viewModel,
  ) =>
      BankPickerBottomSheet.show(
        context,
        child: Consumer(
          builder: (context, ref, _) {
            // Watch your app's specific feature provider here
            final banksAsync = ref.watch(getBanksProvider(.NG));

            return BankPickerBottomSheet(
              banks: banksAsync.value ?? [],
              isLoading: banksAsync.isLoading,
              errorState: banksAsync.hasError
                  ? banksAsync.error!.toErrorState(
                      ref,
                      variant: .card,
                      onRetry: () => ref.invalidate(getBanksProvider(.NG)),
                    )
                  : null,
            );
          },
        ),
      ).then((bank) {
        if (bank != null) {
          viewModel.selectUSSDBank(bank);
        }
      });
}

/// Edge-USSD-Timeout, then Edge-Pay-Debited if the buyer was debited.
void openUssdTimeout(BuildContext context, PaymentOrchestratorViewModel viewModel, Agreement agreement, String code, String? bank) {
  final nav = Navigator.of(context);
  nav.push(MaterialPageRoute<void>(builder: (ctx) => UssdTimeoutScreen(
        code: code,
        onDialAgain: () => Navigator.of(ctx).pop(),
        onChangeMethod: () {
          Navigator.of(ctx).pop();
          viewModel.changePaymentMethod();
        },
        onDebited: () => Navigator.of(ctx).pushReplacement(MaterialPageRoute<void>(builder: (dctx) => DebitedScreen(
              agreement: agreement,
              sentAt: DateTime.now(),
              bank: bank,
              onCheckAgain: () async {
                Navigator.of(dctx).pop();
                await viewModel.verifyTransaction();
              },
            ))),
      )));
}
