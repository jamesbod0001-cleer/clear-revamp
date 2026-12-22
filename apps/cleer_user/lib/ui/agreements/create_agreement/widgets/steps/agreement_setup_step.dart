import 'package:cleer/ui/abroad/seller_check_screen.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:cleer/ui/agreements/bank_account/bank_account_deal_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/core/extensions/error_ui_extensions.dart';
import 'package:cleer_core/models/agreement/agreement_enums.dart';
import 'package:cleer_core/models/bank/bank.dart';
import 'package:cleer_core/models/payout_destination/payout_destination.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/agreement_numpad_overlay.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/agreement_split_milestones_overlay.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/disbursement_type_selector.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/linked_bank_accounts_bottom_sheet.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/recipient_identity_tile.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/add_bank_account_trigger.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/payout_destination_card.dart';
import 'package:cleer_ui/widgets/menu_section_header.dart';
import 'package:cleer/ui/core/widgets/contact_pick_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class AgreementSetupStep extends HookConsumerWidget {
  const AgreementSetupStep({super.key, required this.type});

  final AgreementType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final state = ref.watch(createAgreementViewModelProvider(type));
    final viewModel = ref.read(createAgreementViewModelProvider(type).notifier);

    String formattedAmount =
        state.value?.formData.amount != null &&
            state.value!.formData.amount.isNotEmpty
        ? NumberFormat(
            '#,###.##',
          ).format(double.parse(state.value!.formData.amount))
        : '';

    final TextEditingController amountController = useTextEditingController(
      text: formattedAmount,
    );

    final ValueNotifier<Bank?> selectedBank = useState<Bank?>(
      state.value?.formData.recipientBank,
    );
    final bankController = useTextEditingController(
      text: selectedBank.value?.name,
    );
    final TextEditingController accountNumberController =
        useTextEditingController(
          text: state.value?.formData.recipientAccountNumber,
        );

    final selectedPayoutDestination = useState<PayoutDestination?>(null);

    final ValueNotifier<AgreementCategory?> selectedCategory =
        useState<AgreementCategory?>(state.value?.formData.category);
    final categoryController = useTextEditingController(
      text: selectedCategory.value?.label,
    );

    final ValueNotifier<DisbursementType?> selectedDisbursementType =
        useState<DisbursementType?>(state.value?.formData.disbursementType);

    useEffect(() {
      bankController.text = selectedBank.value?.name ?? '';
      return null;
    }, [selectedBank.value]);

    useEffect(() {
      categoryController.text = selectedCategory.value?.label ?? '';
      if (selectedCategory.value == .physicalGoods) {
        selectedDisbursementType.value = .oneTime;
      }
      return null;
    }, [selectedCategory.value]);


    useEffect(
      () {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          viewModel.onFormChanged(
            state.value!.formData.copyWith(
              amount: amountController.text.replaceAll(',', ''),
              recipientBank: selectedBank.value,
              recipientAccountNumber: accountNumberController.text,
              category: selectedCategory.value,
              disbursementType: selectedDisbursementType.value,
            ),
          );
        });
        return null;
      },
      [
        selectedCategory.value,
        amountController.text,
        selectedBank.value,
        accountNumberController.text,
        selectedDisbursementType.value,
      ],
    );

    useEffect(() {
      if (selectedPayoutDestination.value != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          viewModel.onFormChanged(
            state.value!.formData.copyWith(
              payoutDestination: selectedPayoutDestination.value,
            ),
          );
        });
      }
      return null;
    }, [selectedPayoutDestination.value]);

    bool isRecipientDetailsValid =
        selectedBank.value != null && accountNumberController.text.length == 10;

    final resolveRecipientDetailsCommand =
        viewModel.resolveRecipientDetailsCommand;

    // useEffect(() {
    //   // 1. Instantly clear old errors and old values the millisecond they type
    //   resolveRecipientDetailsCommand.clearErrors();
    //   resolveRecipientDetailsCommand.value = null;
    //
    //   Timer? debounceTimer;
    //
    //   if (isRecipientDetailsValid) {
    //     // Wait 500ms before hitting the API.
    //     debounceTimer = Timer(const Duration(milliseconds: 500), () {
    //       resolveRecipientDetailsCommand.run();
    //     });
    //   }
    //
    //   // Cleanup the timer
    //   return () => debounceTimer?.cancel();
    // }, [selectedBank.value, accountNumberController.text]);

    useEffect(() {
      resolveRecipientDetailsCommand.clearErrors();
      if (isRecipientDetailsValid) {
        // WidgetsBinding.instance.addPostFrameCallback((_) {
        // viewModel.resolveRecipientDetails();
        resolveRecipientDetailsCommand.run();
        // });
      } else {
        resolveRecipientDetailsCommand.value = null;
      }
      return null;
    }, [selectedBank.value, accountNumberController.text]);

    final formData = state.value?.formData;
    final resolution = formData?.recipientResolution;

    bool isFormCompleteAndValid() {
      return switch (type) {
        AgreementType.send =>
          ((formData?.amount.isNotEmpty ?? false) &&
                  (double.tryParse(formData?.amount ?? '') ?? 0) >= CleerRules.minDealAmount) &&
              ((formData?.payToBank ?? false)
                  ? (formData?.recipientAccountNumber.length == 10) &&
                      (formData?.recipientBank != null) &&
                      (resolution != null)
                  // Pay again names a finished deal instead of a number (the server finds the seller's number).
                  : (formData?.repeatOf.isNotEmpty ?? false) || RegExp(r'^\+234\d{10}$').hasMatch(formData?.invitedPhone ?? '')) &&
              (formData?.disbursementType != null) &&
              (formData?.category != null) &&
              (formData?.category == .physicalGoods
                  ? formData?.disbursementType == .oneTime
                  : true),
        AgreementType.request =>
          ((formData?.amount.isNotEmpty ?? false) &&
                  (double.tryParse(formData?.amount ?? '') ?? 0) >= CleerRules.minDealAmount) &&
              (formData?.payoutDestination != null) &&
              (formData?.disbursementType != null) &&
              (formData?.category != null) &&
              (formData?.category == .physicalGoods
                  ? formData?.disbursementType == .oneTime
                  : true),
      };
    }

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        // If didPop is true, the screen is already closing.
        if (didPop) return;

        // If didPop is false, we are on Step 2 or 3.
        // Just move the internal state back.
        viewModel.moveStepBack();
      },
      child: Form(
        onChanged: () {
          viewModel.onFormChanged(
            state.value!.formData.copyWith(
              amount: amountController.text.replaceAll(',', ''),
              recipientBank: selectedBank.value,
              recipientAccountNumber: accountNumberController.text,
              category: selectedCategory.value,
            ),
          );
        },
        child: ResponsiveLayout(
          mobile: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: Dimens.of(context).edgeInsetsScreenHorizontal.copyWith(top: 16, bottom: 16),
                  children: [
                    if (viewModel.prefill?.cleanItem case final item?) ...[
                      _PrefillNote(item: item, phone: viewModel.prefill!.cleanPhone),
                      const Gap(16),
                    ],
                    Row(children: [
                      _CategoryCard(
                        icon: PhosphorIconsDuotone.package,
                        label: tr.physicalGoodsLabel,
                        example: tr.electronicsFashion,
                        selected: selectedCategory.value == AgreementCategory.physicalGoods,
                        onTap: () => selectedCategory.value = AgreementCategory.physicalGoods,
                      ),
                      const Gap(8),
                      _CategoryCard(
                        icon: PhosphorIconsDuotone.briefcase,
                        label: tr.servicesWorkLabel,
                        example: tr.freelanceRepairs,
                        selected: selectedCategory.value == AgreementCategory.servicesWork,
                        onTap: () => selectedCategory.value = AgreementCategory.servicesWork,
                      ),
                    ]),
                    const Gap(22),
                    InkWell(
                      onTap: () => _showAgreementNumpadOverlay(context, amountController, ref: ref),
                      borderRadius: BorderRadius.circular(12),
                      child: Column(children: [
                        Text(type.isSend ? tr.howMuchAreYouSending : tr.howMuchAreYouRequesting,
                            style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                        const Gap(8),
                        Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${l10n.nairaSign}${amountController.text.isEmpty ? '0' : amountController.text}',
                                style: context.typo.displayMedium.copyWith(
                                    fontSize: 52, fontWeight: FontWeight.w600, letterSpacing: -1.5, color: context.color.secondary),
                              ),
                            ),
                          ),
                          const Gap(4),
                          Container(width: 3, height: 48, decoration: BoxDecoration(color: context.color.primaryBlue, borderRadius: BorderRadius.circular(2))),
                        ]),
                        const Gap(10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(color: context.color.grayComponent, borderRadius: BorderRadius.circular(20)),
                          child: Text(
                            // The buyer-pays figure, to the kobo, exactly as the review step shows it.
                            tr.paymentFeeChip(naira(
                              PaymentBreakdown.of(item: double.tryParse(amountController.text.replaceAll(',', '')) ?? 0).buyerFee,
                            )),
                            style: context.typo.bodySmall.copyWith(color: context.color.grey800),
                          ),
                        ),
                      ]),
                    ),
                    const Gap(24),
                    _PaymentDestinationSection(
                      type: type,
                      formData: formData,
                      bankController: bankController,
                      accountNumberController: accountNumberController,
                      selectedBank: selectedBank,
                      selectedPayoutDestination: selectedPayoutDestination,
                    ),
                    if (selectedCategory.value != null && selectedCategory.value != .physicalGoods) ...[
                      const Gap(16),
                      _DisbursementTypeSection(
                        selectedType: selectedDisbursementType.value,
                        onChanged: (v) => selectedDisbursementType.value = v,
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: Dimens.of(context).edgeInsetsScreenHorizontal.copyWith(top: 10, bottom: 20),
                child: PrimaryButton(
                  onPressed: isFormCompleteAndValid() ? () => _handleNextStep(context, viewModel, formData) : null,
                  child: Text(tr.continueText),
                ),
              ),
            ],
          ),
          desktop: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: Dimens.of(context).edgeInsetsScreenHorizontal.copyWith(
                  top: context.isTablet
                      ? Dimens.padding.p20
                      : Dimens.padding.p28,
                  bottom: Dimens.padding.p20,
                ),
                sliver: SliverToBoxAdapter(
                  child: Align(
                    alignment: .centerLeft,
                    child: InkWell(
                      onTap: () => context.pop(),
                      borderRadius: .circular(Dimens.radius.r4),
                      child: Row(
                        mainAxisSize: .min,
                        children: [
                          PhosphorIcon(
                            PhosphorIconsRegular.arrowLeft,
                            color: AppColors.brandDeep,
                            size: Dimens.size.s20,
                          ),
                          Gap(Dimens.spacing.sp8),
                          Text(
                            l10n.back,
                            style: context.typo.bodyMedium.copyWith(
                              color: AppColors.brandDeep,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: Dimens.of(context).edgeInsetsScreenHorizontal.copyWith(
                  bottom: Dimens.padding.p32,
                ),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    crossAxisAlignment: .start,
                    children: [
                      Expanded(
                        flex: context.isTablet ? 421 : 572,
                        child: Container(
                          decoration: BoxDecoration(
                            color: context.color.white,
                            borderRadius: .circular(Dimens.radius.r12),
                          ),
                          padding: .all(Dimens.padding.p12),
                          child: Column(
                            mainAxisSize: .min,
                            children: [
                              AgreementNumpad(
                                initialAmount: amountController.text.replaceAll(
                                  ',',
                                  '',
                                ),
                                type: type,
                                onChanged: (value) {
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    amountController.text =
                                        NumpadLogic.formatAmount(value);
                                    ref
                                        .read(
                                          createAgreementViewModelProvider(
                                            type,
                                          ).notifier,
                                        )
                                        .onFormChanged(
                                          ref
                                              .watch(
                                                createAgreementViewModelProvider(
                                                  type,
                                                ),
                                              )
                                              .value!
                                              .formData
                                              .copyWith(amount: value),
                                        );
                                  });
                                },
                              ),
                              Gap(Dimens.spacing.sp20),
                              _PaymentDestinationSection(
                                type: type,
                                formData: formData,
                                bankController: bankController,
                                accountNumberController:
                                    accountNumberController,
                                selectedBank: selectedBank,
                                selectedPayoutDestination:
                                    selectedPayoutDestination,
                              ),
                            ],
                          ),
                        ),
                      ),
                      Gap(
                        context.isTablet
                            ? Dimens.spacing.sp40
                            : Dimens.spacing.sp55,
                      ),
                      Expanded(
                        flex: context.isTablet ? 357 : 485,
                        child: Column(
                          children: [
                            CustomTextFormField(
                              controller: categoryController,
                              labelText: l10n.paymentCategory,
                              readOnly: true,
                              onTap: () => _showCategoryPickerBottomSheet(
                                context,
                                selectedCategory,
                              ),
                              suffixIcon: IconButton(
                                onPressed: () => _showCategoryPickerBottomSheet(
                                  context,
                                  selectedCategory,
                                ),
                                icon: PhosphorIcon(
                                  PhosphorIconsRegular.caretDown,
                                  color: AppColors.brandDeep,
                                ),
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return l10n.fieldRequired(tr.paymentCategory0e92b);
                                }
                                return null;
                              },
                            ),
                            if (selectedCategory.value != null &&
                                selectedCategory.value != .physicalGoods) ...[
                              Gap(Dimens.spacing.sp40),
                              _DisbursementTypeSection(
                                selectedType: selectedDisbursementType.value,
                                onChanged: (value) {
                                  selectedDisbursementType.value = value;
                                  viewModel.onFormChanged(
                                    state.value!.formData.copyWith(
                                      disbursementType: value,
                                    ),
                                  );
                                },
                              ),
                            ],
                            Gap(
                              context.isTablet
                                  ? Dimens.spacing.sp32
                                  : Dimens.spacing.sp54,
                            ),
                            PrimaryButton(
                              onPressed: isFormCompleteAndValid()
                                  ? () => _handleNextStep(
                                      context,
                                      viewModel,
                                      formData,
                                    )
                                  : null,
                              child: Text(l10n.next),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAgreementNumpadOverlay(
    BuildContext context,
    TextEditingController amountController, {
    bool isAutomaticallyOpened = false,
    required WidgetRef ref,
  }) => showDialog(
    context: context,
    useRootNavigator: false,
    fullscreenDialog: true,
    useSafeArea: false,
    animationStyle: .new(
      curve: Curves.easeInOut,
      duration: const Duration(milliseconds: 200),
    ),
    builder: (context) => AgreementNumpadOverlay(
      initialAmount: amountController.text.replaceAll(',', ''),
      type: type,
      onSubmitted: (value) {
        amountController.text = NumpadLogic.formatAmount(value);
        ref
            .read(createAgreementViewModelProvider(type).notifier)
            .onFormChanged(
              ref
                  .watch(createAgreementViewModelProvider(type))
                  .value!
                  .formData
                  .copyWith(amount: value),
            );
      },
      isAutomaticallyOpened: isAutomaticallyOpened,
    ),
  );

  void _showCategoryPickerBottomSheet(
    BuildContext context,
    ValueNotifier<AgreementCategory?> selectedCategory,
  ) =>
      CustomBottomSheet.show(
        context: context,
        scrollable: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppLocalizations.of(context)!.selectCategory,
              style: context.typo.headlineSmall,
            ),
            Gap(Dimens.spacing.sp24),
            ListView.separated(
              shrinkWrap: true,
              itemBuilder: (BuildContext context, int index) {
                final category = AgreementCategory.values[index];
                return Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    if (index == 0)
                      Divider(
                        color: context.color.outline,
                        height: Dimens.size.s1,
                        thickness: Dimens.size.s1,
                      ),
                    Material(
                      color: context.color.transparent,
                      child: InkWell(
                        onTap: () => context.pop(category),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: Dimens.padding.p8,
                            vertical: Dimens.padding.p12,
                          ),
                          child: Column(
                            crossAxisAlignment: .start,
                            children: [
                              Text(
                                category.label,
                                style: context.typo.bodyLarge.copyWith(
                                  color: context.color.grey800,
                                ),
                              ),
                              Text(
                                category.examples,
                                style: context.typo.bodyMedium.copyWith(
                                  color: context.color.grey600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (index == AgreementCategory.values.length - 1)
                      Divider(
                        color: context.color.outline,
                        height: Dimens.size.s1,
                        thickness: Dimens.size.s1,
                      ),
                  ],
                );
              },
              separatorBuilder: (BuildContext context, int index) {
                return Divider(
                  color: context.color.outline,
                  height: Dimens.size.s1,
                  thickness: Dimens.size.s1,
                );
              },
              itemCount: AgreementCategory.values.length,
            ),
          ],
        ),
      ).then((value) {
        if (value != null) {
          selectedCategory.value = value;
        }
      });

  void _handleNextStep(
    BuildContext context,
    CreateAgreementViewModel viewModel,
    CreateAgreementFormData? formData,
  ) {
    if (formData?.disbursementType == DisbursementType.milestones) {
      showDialog(
        context: context,
        useRootNavigator: false,
        fullscreenDialog: true,
        useSafeArea: false,
        animationStyle: AnimationStyle(
          curve: Curves.easeInOut,
          duration: const Duration(milliseconds: 200),
        ),
        builder: (context) => AgreementSplitMilestonesOverlay(type: type),
      );
    } else {
      viewModel.moveToNextStep();
    }
  }
}

class _PaymentDestinationSection extends ConsumerWidget {
  const _PaymentDestinationSection({
    required this.type,
    required this.formData,
    required this.bankController,
    required this.accountNumberController,
    required this.selectedBank,
    required this.selectedPayoutDestination,
  });

  final AgreementType type;
  final CreateAgreementFormData? formData;
  final TextEditingController bankController;
  final TextEditingController accountNumberController;
  final ValueNotifier<Bank?> selectedBank;
  final ValueNotifier<PayoutDestination?> selectedPayoutDestination;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final vm = ref.read(createAgreementViewModelProvider(type).notifier);
    if (type == AgreementType.send && !(formData?.payToBank ?? false) && (formData?.repeatOf.isNotEmpty ?? false)) {
      return _RepeatRecipient(name: formData!.repeatName, initials: formData!.repeatInitials, onSomeoneElse: vm.clearRepeat);
    }
    if (type == AgreementType.send && !(formData?.payToBank ?? false)) {
      return _PhoneRecipient(
        initial: formData?.invitedPhone ?? '',
        onChanged: (e164) => vm.onFormChanged(ref.read(createAgreementViewModelProvider(type)).value!.formData.copyWith(invitedPhone: e164)),
        // Paying a bank account is its own server-checked flow: the wizard cannot save someone else's account.
        onUseBank: () {
          final form = ref.read(createAgreementViewModelProvider(type)).value?.formData;
          final amount = double.tryParse(form?.amount ?? '') ?? 0;
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => BankAccountDealScreen(
            initialAmount: amount > 0 ? form!.amount : null,
            initialDescription: form?.description,
          )));
        },
      );
    }
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        MenuSectionHeader(
          title: type == AgreementType.send
              ? l10n.recipientDetails
              : l10n.payoutDestination,
        ),
        Visibility(
          visible: type == AgreementType.send,
          replacement: Builder(
            builder: (context) {
              final userPayoutDestinationsState = ref.watch(
                userPayoutDestinationsProvider,
              );

              return userPayoutDestinationsState.when(
                data: (List<PayoutDestination> payoutDestinations) {
                  if (payoutDestinations.isEmpty) {
                    return AddBankAccountTrigger.card(
                      onResult: (payoutDestination) {
                        selectedPayoutDestination.value = payoutDestination;
                      },
                    );
                  } else {
                    if (formData?.payoutDestination != null) {
                      final payoutDestination = formData!.payoutDestination!;
                      return PayoutDestinationCard(
                        payoutDestination: payoutDestination,
                        action: GestureDetector(
                          onTap: () => _showLinkedBankAccountsBottomSheet(
                            context,
                            selectedPayoutDestination,
                          ),
                          child: Text(
                            AppLocalizations.of(context)!.change,
                            style: context.typo.bodyLink.copyWith(
                              color: AppColors.brandDeep,
                              decorationColor: AppColors.brandDeep,
                            ),
                          ),
                        ),
                      );
                    }
                    return Align(
                      alignment: .centerLeft,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: context.color.transparent,
                          foregroundColor: AppColors.brandDeep,
                          minimumSize: const Size(0, 0),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => _showLinkedBankAccountsBottomSheet(
                          context,
                          selectedPayoutDestination,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Assets.images.bank.image(
                              width: Dimens.size.s23,
                              height: Dimens.size.s23,
                            ),
                            Gap(Dimens.spacing.sp5),
                            Text(
                              l10n.selectPayoutDestination,
                              style: context.typo.bodyLink.copyWith(
                                color: AppColors.brandDeep,
                                decorationColor: AppColors.brandDeep,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                },
                error: (Object error, StackTrace stackTrace) {
                  return const SizedBox.shrink();
                },
                loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
              );
            },
          ),
          child: Column(
            mainAxisSize: .min,
            children: [
              CustomTextFormField(
                controller: bankController,
                labelText: l10n.selectBank,
                readOnly: true,
                onTap: () => _showBankPickerBottomSheet(context, selectedBank),
                suffixIcon: IconButton(
                  onPressed: () =>
                      _showBankPickerBottomSheet(context, selectedBank),
                  icon: PhosphorIcon(
                    PhosphorIconsRegular.caretDown,
                    color: AppColors.brandDeep,
                  ),
                ),
              ),
              Gap(Dimens.spacing.sp20),
              CustomTextFormField(
                controller: accountNumberController,
                labelText: l10n.accountNumber,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(10),
                  FilteringTextInputFormatter.digitsOnly,
                ],
                textInputType: TextInputType.number,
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
              RecipientIdentityTile(type: type),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => vm.onFormChanged(ref.read(createAgreementViewModelProvider(type)).value!.formData.copyWith(payToBank: false)),
                  child: Text(tr.useAPhoneNumberInstead),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showBankPickerBottomSheet(
    BuildContext context,
    ValueNotifier<Bank?> selectedBank,
  ) =>
      BankPickerBottomSheet.show(
        context,
        child: Consumer(
          builder: (context, ref, _) {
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
        }
      });

  void _showLinkedBankAccountsBottomSheet(
    BuildContext context,
    ValueNotifier<PayoutDestination?> selectedPayoutDestination,
  ) => LinkedBankAccountsBottomSheet.show(context).then((payoutDestination) {
    if (payoutDestination != null) {
      selectedPayoutDestination.value = payoutDestination;
    }
  });
}

class _DisbursementTypeSection extends StatelessWidget {
  const _DisbursementTypeSection({
    required this.selectedType,
    required this.onChanged,
  });

  final DisbursementType? selectedType;
  final ValueChanged<DisbursementType?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Column(
      children: [
        MenuSectionHeader(title: l10n.howWillThePaymentBeReleased),
        DisbursementTypeSelector(
          selectedType: selectedType,
          onChanged: onChanged,
        ),
      ],
    );
  }
}


class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.icon, required this.label, required this.example, required this.selected, required this.onTap});
  final PhosphorIconData icon;
  final String label, example;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: context.color.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: selected ? AppColors.brandDeep : context.color.outline, width: 2),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                PhosphorIcon(icon, size: 20, color: selected ? context.color.secondary : context.color.grey600),
                const Spacer(),
                if (selected) PhosphorIcon(PhosphorIconsFill.checkCircle, size: 18, color: context.color.secondary),
              ]),
              const Gap(6),
              Text(label, style: context.typo.labelMedium),
              Text(example, style: context.typo.bodySmall.copyWith(color: context.color.grey600, fontSize: 11)),
            ]),
          ),
        ),
      );
}


/// Prototype step 2: find the person by number; anyone not on Cleer gets an invite link.
class _PhoneRecipient extends HookConsumerWidget {
  const _PhoneRecipient({required this.initial, required this.onChanged, required this.onUseBank});
  final String initial;
  final ValueChanged<String> onChanged;
  final VoidCallback onUseBank;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = useTextEditingController(text: initial.replaceFirst('+234', ''));
    useListenable(phone);
    final national = phone.text.replaceAll(' ', '').replaceFirst(RegExp(r'^0'), '');
    final valid = national.length == 10;
    final result = useState<Map<String, dynamic>?>(null);
    final error = useState<String?>(null);
    useEffect(() {
      result.value = null;
      error.value = null;
      if (!valid) {
        Future.microtask(() => onChanged(''));
        return null;
      }
      var live = true;
      () async {
        try {
          final r = await runGrowth(ref.read(growthRepositoryProvider), 'lookupRecipient', {'phone': '+234$national'});
          if (!live) return;
          result.value = Map<String, dynamic>.from(r as Map);
          onChanged('+234$national');
        } catch (e) {
          if (!live) return;
          error.value = failureText(e);
          onChanged('');
        }
      }();
      return () => live = false;
    }, [national]);
    final c = context.color;
    final r = result.value;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.whoAreYouPaying, style: context.typo.labelMedium.copyWith(color: c.grey800)),
      const Gap(6),
      TextField(
        controller: phone,
        keyboardType: TextInputType.phone,
        inputFormatters: const [NigerianPhoneInputFormatter()],
        decoration: InputDecoration(
          prefix: null,
          prefixIcon: Padding(padding: const EdgeInsets.fromLTRB(14, 14, 8, 14), child: Text('+234', style: context.typo.bodyLarge)),
          prefixIconConstraints: const BoxConstraints(),
          hintText: tr.phoneNumberLabel,
          // Pick the person from the phone's contacts instead of typing their number.
          suffixIcon: ContactPickButton(
            onPicked: (contact) {
              final picked = numberFromContact(contact);
              if (picked.e164 == null) {
                error.value = picked.problem;
                return;
              }
              phone.text = picked.e164!.substring(4);
            },
            onProblem: (message) => error.value = message,
          ),
        ),
      ),
      if (error.value != null) ...[
        const Gap(8),
        Text(error.value!, style: context.typo.bodySmall.copyWith(color: c.error)),
      ],
      if (r != null) ...[
        const Gap(8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: r['found'] == true ? c.successLight : AppColors.brandTint,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(children: [
            PhosphorIcon(
              r['found'] == true ? PhosphorIconsFill.sealCheck : PhosphorIconsDuotone.paperPlaneTilt,
              size: 20,
              color: r['found'] == true ? c.success : c.secondary,
            ),
            const Gap(10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r['found'] == true ? '${r['name']}' : tr.notOnCleerYet, style: context.typo.labelMedium),
                Text(
                  r['found'] == true ? tr.trustedBy('${r['trustScore'] ?? '—'}', '${r['completedCount'] ?? 0}') : tr.weWillGiveYouALink,
                  style: context.typo.bodySmall.copyWith(color: c.grey800),
                ),
              ]),
            ),
            // The full seller check: ID, business, where payouts go, deals, stars and disputes lost.
            if (r['found'] == true)
              TextButton(
                key: const ValueKey('check-seller'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SellerCheckScreen(record: r))),
                child: Text(tr.xtraSellerCheckOpen),
              ),
          ]),
        ),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(onPressed: onUseBank, child: Text(tr.useABankAccountInstead)),
      ),
    ]);
  }
}

/// Pay again: the person this deal goes to, from a deal that finished well. Their number stays with Cleer.
class _RepeatRecipient extends StatelessWidget {
  const _RepeatRecipient({required this.name, required this.initials, required this.onSomeoneElse});
  final String name, initials;
  final VoidCallback onSomeoneElse;

  @override
  Widget build(BuildContext context) {
    final c = context.color;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.whoAreYouPaying, style: context.typo.labelMedium.copyWith(color: c.grey800)),
      const Gap(6),
      Container(
        key: const ValueKey('repeat-recipient'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: c.successLight, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(color: AppColors.green100, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Text(initials, style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.brandDeep)),
          ),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: context.typo.labelMedium),
              Text(tr.payAgainBefore, style: context.typo.bodySmall.copyWith(color: c.grey800)),
            ]),
          ),
        ]),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(key: const ValueKey('repeat-someone-else'), onPressed: onSomeoneElse, child: Text(tr.payAgainSomeoneElse)),
      ),
    ]);
  }
}

/// Opened from Find a product: what is being bought, and a reminder to agree the price with the shop first.
class _PrefillNote extends StatelessWidget {
  const _PrefillNote({required this.item, required this.phone});
  final String item;
  final String? phone;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(TextSpan(style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.grey1000), children: [
            const TextSpan(text: 'Buying '),
            TextSpan(text: item, style: const TextStyle(fontWeight: FontWeight.w700)),
          ])),
          const Gap(4),
          Text(tr.agreedAPriceWithTheShop,
              style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey700)),
          if (phone != null) ...[
            const Gap(8),
            OutlinedButton.icon(
              onPressed: () async {
                try {
                  if (await launchUrl(Uri(scheme: 'tel', path: phone))) return;
                } catch (_) {
                  // Desktop browsers and some devices cannot place calls.
                }
                await Clipboard.setData(ClipboardData(text: phone!));
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.numberCopied('$phone'))));
              },
              icon: const PhosphorIcon(PhosphorIconsBold.phone, size: 14),
              label: Text(tr.callTheShop),
            ),
          ],
        ]),
      );
}
