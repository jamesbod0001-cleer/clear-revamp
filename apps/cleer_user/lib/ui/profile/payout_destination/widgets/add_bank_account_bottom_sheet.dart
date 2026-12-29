import 'package:cleer/domain/providers/security_lock_provider.dart';
import 'package:cleer/ui/security/takeover/takeover_screens.dart';
import 'package:cleer/ui/common/money_move_gate.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/ui/core/extensions/error_ui_extensions.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/form_error.dart';
import 'package:cleer/ui/profile/payout_destination/view_model/payout_destination_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class AddBankAccountBottomSheet extends HookConsumerWidget {
  const AddBankAccountBottomSheet({super.key});

  static Future<PayoutDestination?> show(BuildContext context) =>
      CustomBottomSheet.show<PayoutDestination>(
        context: context,
        isDismissible: true,
        child: const AddBankAccountBottomSheet(),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    ref.watch(getBanksProvider(CountryCode.NG));

    ref.watch(payoutDestinationViewModelProvider);
    final viewModel = ref.read(payoutDestinationViewModelProvider.notifier);
    final resolveAccountCommand =
        viewModel.resolveAccountForPayoutDestinationCommand;
    final createPayoutDestinationCommand =
        viewModel.createPayoutDestinationCommand;

    final ValueNotifier<Bank?> selectedBank = useState<Bank?>(null);
    final bankController = useTextEditingController(
      text: selectedBank.value?.name,
    );

    final TextEditingController accountNumberController =
        useTextEditingController();
    useListenable(accountNumberController);
    useListenable(resolveAccountCommand.isRunning);

    bool isFormValid =
        (selectedBank.value != null) &&
        (accountNumberController.text.length == 10);

    useEffect(() {
      void onCreated() {
        final destination = createPayoutDestinationCommand.value;
        if (destination != null && context.mounted) context.pop(destination);
      }

      createPayoutDestinationCommand.addListener(onCreated);
      return () => createPayoutDestinationCommand.removeListener(onCreated);
    }, [createPayoutDestinationCommand]);

    useEffect(() {
      createPayoutDestinationCommand.clearErrors();
      // Feed the live text to the ViewModel so the loop knows what to look for
      viewModel.updateResolutionTargets(
        selectedBank.value?.code,
        accountNumberController.text,
      );

      if (isFormValid) {
        resolveAccountCommand.clearErrors();
        resolveAccountCommand.value = '';
        // The loop inside handles the 500ms delay, so we run instantly here
        resolveAccountCommand.run(
          ResolveAccountParams(
            bankCode: selectedBank.value!.code,
            accountNumber: accountNumberController.text,
          ),
        );
      } else {
        // Eager reset if they hit backspace
        resolveAccountCommand.clearErrors();
        resolveAccountCommand.value = '';
        createPayoutDestinationCommand.value = null;
      }
      return null;
    }, [isFormValid, selectedBank.value, accountNumberController.text]);

    // useEffect(() {
    //   resolveAccountCommand.clearErrors();
    //   // createPayoutDestinationCommand.clearErrors();
    //   if (isFormValid) {
    //     resolveAccountCommand.run(
    //       ResolveAccountParams(
    //         bankCode: selectedBank.value!.code,
    //         accountNumber: accountNumberController.text,
    //       ),
    //     );
    //   } else {
    //     resolveAccountCommand.value = '';
    //     createPayoutDestinationCommand.value = null;
    //   }
    //   return null;
    // }, [isFormValid, selectedBank.value, accountNumberController.text]);

    return Stack(
      children: [
        SingleChildScrollView(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            children: [
              Text(l10n.addBankAccount, style: context.typo.headlineSmall),
              ValueListenableBuilder(
                valueListenable: createPayoutDestinationCommand.errors,
                builder: (context, error, _) => FormError(
                  hasError: error != null,
                  errorMessage: error == null
                      ? null
                       : userErrorText(
                          error.error,
                          message: switch (error.error) {
                            UnknownDataFailure(:final code, :final message)
                                when code == 'BANK_ACCOUNT_ALREADY_LINKED' || code == 'BANK_OWNER_REQUIRED' => message,
                            _ => null,
                          },
                        ),
                ),
              ),
              Gap(Dimens.spacing.sp24),
              ValueListenableBuilder(
                valueListenable:
                    viewModel.resolveAccountForPayoutDestinationCommand.errors,
                builder: (BuildContext context, error, Widget? child) {
                  final isOffline = ref.watch(isOfflineProvider);
                  if (isOffline) return const SizedBox.shrink();
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FormError(
                        hasError: error != null,
                        errorMessage: error == null ? null : userErrorText(error.error),
                      ),
                      if (error != null && isFormValid && !resolveAccountCommand.isRunning.value)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () {
                              resolveAccountCommand.clearErrors();
                              resolveAccountCommand.run(
                                ResolveAccountParams(
                                  bankCode: selectedBank.value!.code,
                                  accountNumber: accountNumberController.text,
                                ),
                              );
                            },
                            child: Text(l10n.tryAgain),
                          ),
                        ),
                    ],
                  );
                },
              ),
              // Prototype v2: the banks most people use, one tap each. Only ones the bank list has are shown.
              Builder(builder: (context) {
                final popular = popularBanks(ref.watch(getBanksProvider(.NG)).value ?? const []);
                if (popular.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: EdgeInsets.only(bottom: Dimens.spacing.sp12),
                  child: Wrap(
                    key: const ValueKey('popular-banks'),
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(tr.pfxPopularBanks, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                      for (final (label, bank) in popular)
                        ChoiceChip(
                          key: ValueKey('popular-bank-$label'),
                          label: Text(label),
                          selected: selectedBank.value?.code == bank.code,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) {
                            selectedBank.value = bank;
                            bankController.text = bank.name;
                          },
                        ),
                    ],
                  ),
                );
              }),
              CustomTextFormField(
                controller: bankController,
                labelText: l10n.selectBank,
                readOnly: true,
                onTap: () => _showBankPickerBottomSheet(
                  context,
                  selectedBank,
                  bankController,
                ),
                suffixIcon: IconButton(
                  onPressed: () => _showBankPickerBottomSheet(
                    context,
                    selectedBank,
                    bankController,
                  ),
                  icon: PhosphorIcon(
                    PhosphorIconsRegular.caretDown,
                    color: AppColors.brandDeep,
                  ),
                ),
              ),
              Gap(Dimens.spacing.sp16),
              CustomTextFormField(
                controller: accountNumberController,
                labelText: l10n.accountNumber,
                // Digits first, then the length: a pasted "0266 850 794" must keep all ten digits, not be cut at ten
                // characters with the spaces still in it.
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                // One tap to paste a copied account number, without the long-press menu.
                suffixIcon: TextButton(
                  onPressed: () async {
                    final copied = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
                    final digits = copied.replaceAll(RegExp(r'\D'), '');
                    if (digits.isEmpty) return;
                    final number = digits.length > 10 ? digits.substring(0, 10) : digits;
                    accountNumberController.value = TextEditingValue(
                      text: number,
                      selection: TextSelection.collapsed(offset: number.length),
                    );
                  },
                  child: Text(l10n.pasteAction),
                ),
                textInputType: .number,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return l10n.fieldRequired(tr.accountNumbera2910);
                  }
                  if (value.length != 10) {
                    return l10n.enterAValid10DigitsAccountNumber;
                  }
                  return null;
                },
              ),
              Consumer(
                builder: (context, ref, _) {
                  final isOffline = ref.watch(isOfflineProvider);
                  if (!isOffline) return const SizedBox.shrink();
                  return Padding(
                    padding: EdgeInsets.only(top: Dimens.padding.p16),
                    child: AppErrorState(
                      isOffline: true,
                      onRetry: () {},
                      variant: AppErrorStateVariant.minimal,
                      message:
                          l10n.pleaseCheckYourInternetConnectionAndTryAgain,
                    ),
                  );
                },
              ),
              ValueListenableBuilder(
                valueListenable: resolveAccountCommand.isRunning,
                builder: (BuildContext context, bool isRunning, Widget? child) {
                  if (!isFormValid) {
                    return const SizedBox.shrink();
                  }

                  if (isRunning) {
                    return Padding(
                      padding: EdgeInsets.only(top: Dimens.padding.p16),
                      child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
                    );
                  }
                  return ValueListenableBuilder(
                    valueListenable: resolveAccountCommand,
                    builder:
                        (
                          BuildContext context,
                          String resolveAccountName,
                          Widget? child,
                        ) {
                          if (resolveAccountName.isEmpty) {
                            return SizedBox.shrink();
                          }
                          return Column(
                            mainAxisSize: .min,
                            children: [
                              Gap(Dimens.spacing.sp16),
                              Row(
                                children: [
                                  Padding(
                                    padding: EdgeInsets.only(
                                      top: Dimens.padding.p2,
                                    ),
                                    child: PhosphorIcon(
                                      PhosphorIconsFill.checkCircle,
                                      color: AppColors.cFF1A8244,
                                      size: Dimens.size.s16,
                                    ),
                                  ),
                                  Gap(Dimens.spacing.sp8),
                                  Text(
                                    resolveAccountName,
                                    style: context.typo.bodyMedium.copyWith(
                                      color: context.color.grey600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                  );
                },
              ),
              Gap(Dimens.spacing.sp32),
              // Every newly added account waits before money goes to it (the server's new-bank rule). Say so before the
              // person adds it, not when a payout is late.
              ...[
                Container(
                  key: const ValueKey('add-bank-wait-warning'),
                  padding: .all(Dimens.padding.p8),
                  decoration: BoxDecoration(
                    color: context.color.grayComponent,
                    borderRadius: BorderRadius.circular(Dimens.radius.r8),
                  ),
                  child: Row(
                    crossAxisAlignment: .start,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: Dimens.padding.p3),
                        child: PhosphorIcon(PhosphorIconsRegular.warning, color: context.color.grey800),
                      ),
                      Gap(Dimens.spacing.sp12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(l10n.addBankWaitWarningTitle, style: context.typo.titleSmall.copyWith(color: context.color.grey800)),
                            Text(l10n.addBankWaitWarningBody, style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Gap(Dimens.spacing.sp12),
              ],
              Container(
                padding: .all(Dimens.padding.p8),
                decoration: BoxDecoration(
                  color: context.color.grayComponent,
                  borderRadius: BorderRadius.circular(Dimens.radius.r8),
                ),
                child: Row(
                  crossAxisAlignment: .start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: Dimens.padding.p3),
                      child: PhosphorIcon(
                        PhosphorIconsRegular.info,
                        color: context.color.grey800,
                      ),
                    ),
                    Gap(Dimens.spacing.sp12),
                    Expanded(
                      child: Text(
                        l10n.fundsAreOnlyPaidOutToVerifiedBankAccountsInYourName,
                        style: context.typo.bodyMedium.copyWith(
                          color: context.color.grey800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Gap(Dimens.spacing.sp40),
              ValueListenableBuilder(
                valueListenable: resolveAccountCommand,
                builder:
                    (
                      BuildContext context,
                      String resolveAccountName,
                      Widget? child,
                    ) {
                      return PrimaryButton(
                        onPressed:
                            (isFormValid &&
                                resolveAccountName.isNotEmpty &&
                                !resolveAccountCommand.isRunning.value)
                            ? () async {
                                final account = PayoutDestination(
                                  accountNumber: accountNumberController.text,
                                  bankCode: selectedBank.value!.code,
                                  bankName: selectedBank.value!.name,
                                  accountName: resolveAccountName,
                                );
                                // A new payout bank is where money will go: a shared phone asks again first.
                                if (!await confirmMoneyMove(context, ref, reason: tr.moneyCheckBankReason)) return;
                                // Edge-ID-Takeover: a bank change from a phone that is new to the account is
                                // refused by the server, which locks the account and says why. From a phone it can't
                                // identify, it asks for the account's ID and a selfie first.
                                // When the question can't be answered, nothing is added: the person is told to try again.
                                final actions = ref.read(securityLockActionsProvider);
                                SecurityLock? lock;
                                try {
                                  lock = await actions.guardBankChange();
                                  if (lock != null && lock.needsIdCheck) {
                                    if (!context.mounted) return;
                                    await proveForBankChange(context, ref);
                                    // Asked again either way: a pass lets this change through, and a last failed try
                                    // has locked the account, which is shown below. Backing out changes nothing.
                                    lock = await actions.guardBankChange();
                                    if (lock != null && lock.needsIdCheck) return;
                                  }
                                } catch (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.bankChangeCheckFailed)));
                                  }
                                  return;
                                }
                                if (lock != null) {
                                  if (context.mounted) await showLockIfLocked(context, ref, known: lock);
                                  return;
                                }
                                createPayoutDestinationCommand.run(account);
                              }
                            : null,
                        child: Text(l10n.addAccount),
                      );
                    },
              ),
              Gap(Dimens.spacing.sp20),
            ],
          ),
        ),
        ValueListenableBuilder(
          valueListenable: createPayoutDestinationCommand.isRunning,
          builder: (BuildContext context, bool isRunning, Widget? child) {
            if (isRunning) {
              return Positioned.fill(
                child: Material(
                  color: context.color.background,
                  child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
                ),
              );
            }
            return ValueListenableBuilder(
              valueListenable: createPayoutDestinationCommand,
              builder:
                  (
                    BuildContext context,
                    PayoutDestination? payoutDestination,
                    Widget? child,
                  ) {
                    if (payoutDestination != null) {
                      return Positioned.fill(
                        child: Material(
                          color: context.color.background,
                          child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
                        ),
                      );
                    }
                    return SizedBox.shrink();
                  },
            );
          },
        ),
      ],
    );
  }

  void _showBankPickerBottomSheet(
    BuildContext context,
    ValueNotifier<Bank?> selectedBank,
    TextEditingController bankController,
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
          selectedBank.value = bank;
          bankController.text = bank.name;
        }
      });
}

/// The prototype's "Popular" banks, matched to the bank list by name. Each label appears once, only if the list has it.
const _popular = <(String, String)>[
  ('GTBank', r'guaranty|^gt ?bank'),
  ('Access', r'^access bank'),
  ('Zenith', r'^zenith'),
  ('UBA', r'united bank for africa|^uba\b'),
  ('First Bank', r'^first bank'),
  ('Kuda', r'^kuda'),
  ('OPay', r'^opay|paycom'),
  ('Moniepoint', r'moniepoint'),
];

List<(String, Bank)> popularBanks(List<Bank> banks) => [
      for (final (label, pattern) in _popular)
        if (banks.where((b) => RegExp(pattern, caseSensitive: false).hasMatch(b.name.trim())).firstOrNull case final Bank b) (label, b),
    ];
