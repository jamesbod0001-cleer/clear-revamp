import 'package:cleer/ui/agreements/item_identity/item_identity_widgets.dart';
import 'package:cleer_api/cleer_api.dart' show deliveryRepositoryProvider;
import 'package:cleer/ui/delivery/widgets/delivery_estimate_card.dart';
import 'package:cleer/ui/abroad/abroad_screens.dart' show AbroadProtectScreen;
import 'package:cleer/ui/core/format/lagos_date.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:cleer/ui/ava/widgets/ava_draft_sheet.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/agreement_split_milestones_overlay.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show accountLimitProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

class AdditionalDetailsStep extends HookConsumerWidget {
  const AdditionalDetailsStep({super.key, required this.type});

  final AgreementType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final accountLimit = ref.watch(accountLimitProvider).value;
    final phoneOnly = accountLimit?.tier == KycTier.phone ? accountLimit : null;

    final state = ref.watch(createAgreementViewModelProvider(type));
    final viewModel = ref.read(createAgreementViewModelProvider(type).notifier);

    final ValueNotifier<DateTime?> selectedReleaseDate = useState<DateTime?>(
      state.value?.formData.releaseDate,
    );
    String formattedReleaseDate = selectedReleaseDate.value != null
        ? DateFormat(selectedReleaseDate.value!.year == DateTime.now().year ? 'EEE, d MMM' : 'EEE, d MMM yyyy').format(selectedReleaseDate.value!)
        : '';
    final releaseDateController = useTextEditingController(
      text: formattedReleaseDate,
    );
    final TextEditingController descriptionController =
        useTextEditingController(text: state.value?.formData.description);

    useEffect(() {
      releaseDateController.text = formattedReleaseDate;
      return null;
    }, [selectedReleaseDate.value]);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        viewModel.onFormChanged(
          state.value!.formData.copyWith(
            releaseDate: selectedReleaseDate.value,
            description: descriptionController.text,
          ),
        );
      });
      return null;
    }, [selectedReleaseDate.value, descriptionController.text]);

    final formData = state.value?.formData;
    final goodsDestination = useState<GoodsDestination?>(formData?.goodsDestination);
    final serviceLocation = useState<ServiceLocation?>(formData?.serviceLocation);
    final trustedName = useTextEditingController(text: formData?.trustedPerson?.name);
    final trustedPhone = useTextEditingController(text: formData?.trustedPerson?.phone);
    final trustedRelationship = useState(formData?.trustedPerson?.relationship ?? 'OTHER');
    useListenable(trustedName);
    useListenable(trustedPhone);

    final trustedPhoneDigits = nigerianLocalDigits(trustedPhone.text);
    final trustedComplete = trustedName.text.trim().length > 1 &&
        trustedPhoneDigits.length == 10 &&
        RegExp(r'^[789]').hasMatch(trustedPhoneDigits);
    // Once their details are complete they fold into a summary card; "Change" opens the fields again.
    final editingTrusted = useState(!trustedComplete);
    final needsTrusted = formData?.category == .physicalGoods
        ? goodsDestination.value == GoodsDestination.familyOrFriendInNigeria
        : serviceLocation.value == ServiceLocation.onSiteInNigeria;
    // The buyer says where a one-off purchase of goods goes, so the seller can price delivery when they accept. The
    // address is only used for that: the seller sees the state (or city and country) and never the street or phone.
    final abroad = goodsDestination.value == GoodsDestination.shippedAbroad;
    final askAddress = type.initiatorRole == InitiatorRole.sender && formData?.category == .physicalGoods &&
        formData?.disbursementType == DisbursementType.oneTime && goodsDestination.value != null;
    final nigeriaAddressKey = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final savedDropoff = useFuture(useMemoized(() => askAddress
        ? ref.read(deliveryRepositoryProvider).action('mine', 'myDropoff').then((r) => (r.getOrNull()?['dropoff'] as Map?)?.cast<String, dynamic>()).catchError((_) => null)
        : Future<Map<String, dynamic>?>.value(null), [askAddress]));
    final abroadAddressKey = useMemoized(GlobalKey<AbroadAddressFormState>.new);
    void addressChanged() {
      final current = ref.read(createAgreementViewModelProvider(type)).value?.formData;
      if (current == null) return;
      final PlaceSource? form = abroad ? abroadAddressKey.currentState : nigeriaAddressKey.currentState;
      viewModel.onFormChanged(current.copyWith(dropoff: form?.place));
    }
    // A different kind of destination needs a different address: the one typed for the other no longer applies.
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) => addressChanged());
      return null;
    }, [abroad]);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final current = ref.read(createAgreementViewModelProvider(type)).value?.formData;
        if (current == null) return;
        viewModel.onFormChanged(
          current.copyWith(
            goodsDestination: goodsDestination.value,
            serviceLocation: serviceLocation.value,
            trustedPerson: TrustedPersonDraft(
              name: trustedName.text.trim(),
              phone: trustedPhoneDigits,
              relationship: trustedRelationship.value,
            ),
          ),
        );
      });
      return null;
    }, [goodsDestination.value, serviceLocation.value, trustedName.text, trustedPhone.text, trustedRelationship.value]);

    // On-site work is paid stage by stage, so choosing it puts the deal on stages; Continue then opens the stage
    // editor if none were entered on step 1. Choosing remote again puts back the release type picked before.
    final typeBeforeOnSite = useRef<DisbursementType?>(null);
    void chooseService(ServiceLocation v) {
      serviceLocation.value = v;
      final current = ref.read(createAgreementViewModelProvider(type)).value?.formData;
      if (current == null) return;
      if (v == ServiceLocation.onSiteInNigeria) {
        if (current.disbursementType != DisbursementType.milestones) {
          typeBeforeOnSite.value = current.disbursementType;
          viewModel.onFormChanged(current.copyWith(disbursementType: DisbursementType.milestones));
        }
      } else if (typeBeforeOnSite.value != null) {
        viewModel.onFormChanged(current.copyWith(disbursementType: typeBeforeOnSite.value));
        typeBeforeOnSite.value = null;
      }
    }

    // A staged deal cannot be reviewed without its stages: ask for them here, and the editor moves on once saved.
    void goToReview() {
      final current = ref.read(createAgreementViewModelProvider(type)).value?.formData;
      if (current != null && stagesStillNeeded(current)) {
        showDialog(
          context: context,
          useRootNavigator: false,
          fullscreenDialog: true,
          useSafeArea: false,
          animationStyle: AnimationStyle(curve: Curves.easeInOut, duration: const Duration(milliseconds: 200)),
          builder: (context) => AgreementSplitMilestonesOverlay(type: type),
        );
      } else {
        viewModel.moveToNextStep();
      }
    }

    Widget destinationSection() => _DestinationSection(
          category: formData?.category,
          goodsDestination: goodsDestination.value,
          serviceLocation: serviceLocation.value,
          onGoodsChanged: (v) => goodsDestination.value = v,
          onServiceChanged: chooseService,
          trustedName: trustedName,
          trustedPhone: trustedPhone,
          trustedRelationship: trustedRelationship,
          trustedComplete: trustedComplete,
          editingTrusted: editingTrusted,
          needsTrusted: needsTrusted,
          abroadAllowed: formData?.disbursementType != DisbursementType.milestones,
          viewerIsBuyer: type.isSend,
          address: !askAddress
              ? null
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Gap(Dimens.spacing.sp16),
                  Text(abroad ? l10n.whereAbroadTitle : l10n.whereDeliverTitle, style: context.typo.titleMedium),
                  Gap(Dimens.spacing.sp4),
                  Text(l10n.addressOnlyForPricing, style: context.typo.bodySmall.copyWith(color: context.color.grey700, height: 1.4)),
                  Gap(Dimens.spacing.sp12),
                  // The buyer's last address, one tap to reuse.
                  if (!abroad && savedDropoff.data != null)
                    Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                      key: const ValueKey('useLastAddress'),
                      onPressed: () => nigeriaAddressKey.currentState?.fill(savedDropoff.data!),
                      icon: const Icon(Icons.history, size: 18),
                      label: Text(l10n.useLastAddress),
                    )),
                  if (abroad)
                    AbroadAddressForm(key: abroadAddressKey, onChanged: addressChanged)
                  else
                    DeliveryAddressForm(
                      key: nigeriaAddressKey,
                      askSecondPhone: true,
                      initialName: goodsDestination.value == GoodsDestination.familyOrFriendInNigeria ? trustedName.text.trim() : null,
                      onChanged: addressChanged,
                    ),
                  // What delivery usually costs, before anyone has accepted, and the most the buyer will pay for it.
                  if (!abroad && formData?.dropoff?['state'] is String) ...[
                    Gap(Dimens.spacing.sp12),
                    DeliveryEstimateCard(
                      toState: formData!.dropoff!['state'] as String,
                      itemNgn: double.tryParse(formData.amount.replaceAll(',', '')) ?? 0,
                      initialMax: formData.maxDeliveryFee,
                      onMaxChanged: (v) {
                        final current = ref.read(createAgreementViewModelProvider(type)).value?.formData;
                        if (current != null) viewModel.onFormChanged(current.copyWith(maxDeliveryFee: v));
                      },
                    ),
                  ],
                  if (abroad) ...[
                    Gap(Dimens.spacing.sp8),
                    Text(l10n.abroadDutiesNotice, style: context.typo.bodySmall.copyWith(color: context.color.grey700, height: 1.4)),
                    Gap(Dimens.spacing.sp4),
                    // Only someone still on the phone-only level needs telling, and the figure is the server's.
                    if (phoneOnly != null)
                      Text(phoneOnly.idRequired ? l10n.abroadIdRequiredNotice : l10n.abroadIdAboveNotice(naira(phoneOnly.limit)),
                          key: const Key('abroad-id-notice'), style: context.typo.bodySmall.copyWith(color: context.color.grey700, height: 1.4)),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        key: const Key('abroad-how-honest'),
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AbroadProtectScreen())),
                        child: Text(l10n.xtraProtectTitle),
                      ),
                    ),
                  ],
                ]),
        );

    final destinationComplete = formData?.category == .physicalGoods
        ? goodsDestination.value != null && (!needsTrusted || trustedComplete) && (!askAddress || formData?.dropoff != null)
        : serviceLocation.value != null && (!needsTrusted || trustedComplete);

    // A seller's deal for a phone, tablet or car: the optional IMEI or VIN box, under the description.
    final idKind = formData == null ? null : formItemIdentityKind(formData);
    List<Widget> identityField() => idKind == null ? const [] : [
          Gap(Dimens.spacing.sp12),
          ItemIdentityFields(
            key: ValueKey('item-id-${idKind.code}'),
            kind: idKind,
            initialValue: formData?.itemIdentity ?? '',
            initialValue2: formData?.itemIdentity2 ?? '',
            onChanged: (v, v2) {
              final current = ref.read(createAgreementViewModelProvider(type)).value;
              if (current != null) viewModel.onFormChanged(current.formData.copyWith(itemIdentity: v, itemIdentity2: v2));
            },
          ),
        ];

    final bool isFormComplete =
        (formData == null || formItemIdentityOk(formData)) &&
        destinationComplete &&
        ((formData?.description.isNotEmpty ?? false) &&
            ((formData?.description.length ?? 0) > 2)) &&
        (formData != null && (formData.disbursementType != DisbursementType.oneTime || formData.releaseDate != null));

    return PopScope(
      canPop: false,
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
              releaseDate: selectedReleaseDate.value,
              description: descriptionController.text,
            ),
          );
        },
        child: ResponsiveLayout(
          mobile: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: Dimens.mobile.edgeInsetsScreenHorizontal,
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Gap(Dimens.spacing.sp12),
                    destinationSection(),
                    if (formData?.disbursementType == .oneTime) ...[

                      CustomTextFormField(
                        controller: releaseDateController,
                        labelText: tr.expectedDelivery,
                        readOnly: true,
                        suffixIcon: IconButton(
                          onPressed: () => _showDatePickerBottomSheet(
                            context,
                            selectedReleaseDate,
                          ),
                          icon: PhosphorIcon(
                            PhosphorIconsDuotone.calendarDot,
                            color: AppColors.brandDeep,
                          ),
                        ),
                        onTap: () => _showDatePickerBottomSheet(
                          context,
                          selectedReleaseDate,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return l10n.fieldRequired(tr.releaseDate54ec8);
                          }
                          return null;
                        },
                      ),
                      Gap(Dimens.spacing.sp4),
                      Text(
                        tr.expectedDeliveryHelp,
                        style: context.typo.bodyMedium.copyWith(
                          fontWeight: AppFontWeights.regular,
                          color: context.color.grey600,
                        ),
                      ),
                      Gap(Dimens.spacing.sp20),
                    ],
                    AvaDraftButton(agent: 'AGREEMENT', promptBuilder: () => descriptionController.text, factsBuilder: () => _dealFacts(ref.read(createAgreementViewModelProvider(type)).value?.formData, type), onUse: (draft) {
                      descriptionController.text = draft;
                      final current = ref.read(createAgreementViewModelProvider(type)).value;
                      if (current != null) viewModel.onFormChanged(current.formData.copyWith(description: draft));
                    }),
                    CustomTextFormField(
                      controller: descriptionController,
                      label: Column(
                        crossAxisAlignment: .start,
                        children: [
                          Text(
                            tr.whatsThisFor,
                            style: context.typo.bodyMedium.copyWith(
                              color: context.color.grey600,
                            ),
                          ),
                          Gap(Dimens.spacing.sp4),
                          Text(
                            type == .send
                                ? l10n.whatExactlyAreYouPayingFor
                                : l10n.whatExactlyAreYouReceivingFundsFor,
                            style: context.typo.bodyMedium.copyWith(
                              fontWeight: AppFontWeights.regular,
                              color: context.color.grey600,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 6,
                      minLines: 6,
                      maxLength: 500,
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return l10n.fieldRequired('description');
                        }
                        if (value.length <= 2) {
                          return l10n.fieldTooShort(tr.description, 3);
                        }
                        return null;
                      },
                    ),
                    ...identityField(),
                  ]),
                ),
              ),
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
                    bottom: MediaQuery.of(context).padding.bottom,
                  ),
                  child: Column(
                    mainAxisAlignment: .end,
                    children: [
                      Gap(Dimens.spacing.sp24),
                      PrimaryButton(
                        onPressed: isFormComplete ? goToReview : null,
                        child: Text(tr.reviewAgreement),
                      ),
                      Gap(Dimens.spacing.sp20),
                    ],
                  ),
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
                      onTap: () => viewModel.moveStepBack(),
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
                padding: Dimens.of(context).edgeInsetsScreenHorizontal,
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Gap(Dimens.spacing.sp12),
                    destinationSection(),
                    if (formData?.disbursementType == .oneTime) ...[
                      CustomTextFormField(
                        controller: releaseDateController,
                        labelText: tr.expectedDelivery,
                        readOnly: true,
                        suffixIcon: IconButton(
                          onPressed: () => _showDatePickerBottomSheet(
                            context,
                            selectedReleaseDate,
                          ),
                          icon: PhosphorIcon(
                            PhosphorIconsDuotone.calendarDot,
                            color: AppColors.brandDeep,
                          ),
                        ),
                        onTap: () => _showDatePickerBottomSheet(
                          context,
                          selectedReleaseDate,
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return l10n.fieldRequired(tr.releaseDate54ec8);
                          }
                          return null;
                        },
                      ),
                      Gap(Dimens.spacing.sp4),
                      Text(
                        tr.expectedDeliveryHelp,
                        style: context.typo.bodyMedium.copyWith(
                          fontWeight: AppFontWeights.regular,
                          color: context.color.grey600,
                        ),
                      ),
                      Gap(Dimens.spacing.sp20),
                    ],

                    AvaDraftButton(agent: 'AGREEMENT', promptBuilder: () => descriptionController.text, factsBuilder: () => _dealFacts(ref.read(createAgreementViewModelProvider(type)).value?.formData, type), onUse: (draft) {
                      descriptionController.text = draft;
                      final current = ref.read(createAgreementViewModelProvider(type)).value;
                      if (current != null) viewModel.onFormChanged(current.formData.copyWith(description: draft));
                    }),
                    CustomTextFormField(
                      controller: descriptionController,
                      label: Column(
                        crossAxisAlignment: .start,
                        children: [
                          Text(
                            tr.whatsThisFor,
                            style: context.typo.bodyMedium.copyWith(
                              color: context.color.grey600,
                            ),
                          ),
                          Gap(Dimens.spacing.sp4),
                          Text(
                            type == .send
                                ? l10n.whatExactlyAreYouPayingFor
                                : l10n.whatExactlyAreYouReceivingFundsFor,
                            style: context.typo.bodyMedium.copyWith(
                              fontWeight: AppFontWeights.regular,
                              color: context.color.grey600,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 6,
                      minLines: 6,
                      maxLength: 500,
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return l10n.fieldRequired('description');
                        }
                        if (value.length <= 2) {
                          return l10n.fieldTooShort(tr.description, 3);
                        }
                        return null;
                      },
                    ),
                    ...identityField(),
                  ]),
                ),
              ),
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: Dimens.of(context).edgeInsetsScreenHorizontal
                      .copyWith(bottom: MediaQuery.of(context).padding.bottom),
                  child: Column(
                    mainAxisAlignment: .end,
                    children: [
                      Gap(Dimens.spacing.sp24),
                      PrimaryButton(
                        onPressed: isFormComplete ? goToReview : null,
                        child: Text(tr.reviewAgreement),
                      ),
                      Gap(Dimens.spacing.sp20),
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

  void _showDatePickerBottomSheet(
    BuildContext context,
    ValueNotifier<DateTime?> selectedDate,
  ) =>
      CustomBottomSheet.show<DateTime?>(
        context: context,
        showCancelIcon: true,
        child: DatePickerDialog(
          insetPadding: .only(bottom: Dimens.padding.p24),
          firstDate: lagosToday(),
          lastDate: lagosToday().add(const Duration(days: 60)),
          initialDate: selectedDate.value == null ? null : notBeforeLagosToday(selectedDate.value),
        ),
      ).then((value) {
        if (value != null) {
          selectedDate.value = value;
        }
      });
}

/// "Where is it being delivered?" / "Where is the work done?", the receiver who checks it, and how the money moves.
class _DestinationSection extends StatelessWidget {
  const _DestinationSection({
    required this.category,
    required this.goodsDestination,
    required this.serviceLocation,
    required this.onGoodsChanged,
    required this.onServiceChanged,
    required this.trustedName,
    required this.trustedPhone,
    required this.trustedRelationship,
    required this.trustedComplete,
    required this.editingTrusted,
    required this.needsTrusted,
    this.abroadAllowed = true,
    this.address,
    this.viewerIsBuyer = true,
  });

  /// False when the seller is making the deal (Request payment).
  final bool viewerIsBuyer;

  final AgreementCategory? category;
  final GoodsDestination? goodsDestination;
  final ServiceLocation? serviceLocation;
  final ValueChanged<GoodsDestination> onGoodsChanged;
  final ValueChanged<ServiceLocation> onServiceChanged;
  final TextEditingController trustedName;
  final TextEditingController trustedPhone;
  final ValueNotifier<String> trustedRelationship;
  final bool trustedComplete;
  final ValueNotifier<bool> editingTrusted;
  final bool needsTrusted;
  /// Shipping abroad is for one payment on delivery, not stages.
  final bool abroadAllowed;
  /// Where the buyer's goods go, when the buyer is making the deal.
  final Widget? address;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final category = this.category;
    if (category == null) return const SizedBox.shrink();
    final goods = category == AgreementCategory.physicalGoods;
    final chosen = goods ? goodsDestination != null : serviceLocation != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(goods ? l10n.whereGoodsDelivered : l10n.whereWorkDone, style: context.typo.titleMedium),
        Gap(Dimens.spacing.sp12),
        if (goods) ...[
          _DestinationChoice(
            title: l10n.deliveredInNigeria,
            subtitle: l10n.buyerReceivesInPerson,
            selected: goodsDestination == GoodsDestination.deliveredInNigeria,
            onTap: () => onGoodsChanged(GoodsDestination.deliveredInNigeria),
          ),
          Gap(Dimens.spacing.sp8),
          _DestinationChoice(
            title: l10n.familyOrFriendNigeria,
            subtitle: l10n.familyReceivesAndChecks,
            selected: goodsDestination == GoodsDestination.familyOrFriendInNigeria,
            onTap: () => onGoodsChanged(GoodsDestination.familyOrFriendInNigeria),
          ),
          Gap(Dimens.spacing.sp8),
          // Abroad: the seller ships with DHL, UPS or FedEx (or a courier partner that prices the route) and the
          // buyer reviews that price before paying. Not for staged payments.
          _DestinationChoice(
            title: l10n.shippedAbroad,
            subtitle: l10n.shippedAbroadSub(CleerRules.internationalInspection.inHours),
            selected: goodsDestination == GoodsDestination.shippedAbroad,
            badge: abroadAllowed ? null : l10n.oneOffOnly,
            onTap: abroadAllowed ? () => onGoodsChanged(GoodsDestination.shippedAbroad) : () => _showShippingAbroadNotOpen(context),
          ),
        ] else ...[
          _DestinationChoice(
            title: l10n.doneRemotely,
            subtitle: l10n.designsFilesOnline,
            selected: serviceLocation == ServiceLocation.remotely,
            onTap: () => onServiceChanged(ServiceLocation.remotely),
          ),
          Gap(Dimens.spacing.sp8),
          _DestinationChoice(
            title: l10n.onSiteNigeria,
            subtitle: l10n.onSiteChecks,
            selected: serviceLocation == ServiceLocation.onSiteInNigeria,
            onTap: () => onServiceChanged(ServiceLocation.onSiteInNigeria),
          ),
        ],
        if (needsTrusted) ...[
          Gap(Dimens.spacing.sp16),
          if (trustedComplete && !editingTrusted.value)
            _TrustedPersonSummary(
              name: trustedName.text.trim(),
              phoneDigits: nigerianLocalDigits(trustedPhone.text),
              relationship: trustedRelationship.value,
              role: goods ? l10n.receivesAndChecksForYou : l10n.checksEachStageOnSite,
              onChange: () => editingTrusted.value = true,
            )
          else
            _TrustedPersonFields(
              name: trustedName,
              phone: trustedPhone,
              relationship: trustedRelationship,
              onDone: trustedComplete ? () => editingTrusted.value = false : null,
            ),
        ],
        ?address,
        if (chosen) ...[
          Gap(Dimens.spacing.sp16),
          _MoneyMoves(viewerIsBuyer: viewerIsBuyer),
        ],
        Gap(Dimens.spacing.sp20),
      ],
    );
  }
}

void _showShippingAbroadNotOpen(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l10n.shippingAbroadNotOpenYet, style: context.typo.titleMedium),
          const Gap(6),
          Text(l10n.shippingAbroadNotOpenBody, style: context.typo.bodyMedium.copyWith(color: context.color.grey700, height: 1.5)),
          const Gap(16),
          PrimaryButton(onPressed: () => Navigator.of(sheet).pop(), child: Text(l10n.ok)),
        ]),
      ),
    ),
  );
}

/// Three short lines under the destination choice: who pays, who delivers, when the seller is paid.
class _MoneyMoves extends StatelessWidget {
  const _MoneyMoves({required this.viewerIsBuyer});

  final bool viewerIsBuyer;

  @override
  Widget build(BuildContext context) {
    final steps = viewerIsBuyer
        ? [tr.moneyMovesBuyer1, tr.moneyMovesBuyer2, tr.moneyMovesBuyer3]
        : [tr.moneyMovesSeller1, tr.moneyMovesSeller2, tr.moneyMovesSeller3];
    return Container(
      key: const ValueKey('moneyMoves'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.color.outline),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, s) in steps.indexed) ...[
          if (i > 0) const Gap(8),
          Row(children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
              child: Text(
                '${i + 1}',
                style: context.typo.labelSmall.copyWith(fontWeight: AppFontWeights.semiBold, color: AppColors.brandDeep),
              ),
            ),
            const Gap(10),
            Expanded(child: Text(s, style: context.typo.bodyMedium.copyWith(color: context.color.grey1000))),
          ]),
        ],
      ]),
    );
  }
}

class _DestinationChoice extends StatelessWidget {
  const _DestinationChoice({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  /// Shown instead of a tick when the choice can't be taken yet.
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final unavailable = badge != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.brandTint : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? context.color.primaryBlue : context.color.outline,
          ),
        ),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.typo.bodyMedium.copyWith(
                  fontWeight: AppFontWeights.semiBold,
                  color: unavailable ? context.color.grey600 : null,
                )),
                const Gap(3),
                Text(subtitle, style: context.typo.bodySmall.copyWith(
                  color: context.color.grey600,
                )),
              ],
            ),
          ),
          if (unavailable) ...[
            const Gap(10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: context.color.grayComponent, borderRadius: BorderRadius.circular(10)),
              child: Text(badge!, style: context.typo.labelSmall.copyWith(fontWeight: AppFontWeights.semiBold, color: context.color.grey700)),
            ),
          ],
        ]),
      ),
    );
  }
}

/// The theme's text buttons stretch to full width, which a button beside other content can't do.
final _compactTextButton = TextButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 12));

/// The receiver once their details are complete: name, relationship, number and what they do.
class _TrustedPersonSummary extends StatelessWidget {
  const _TrustedPersonSummary({
    required this.name,
    required this.phoneDigits,
    required this.relationship,
    required this.role,
    required this.onChange,
  });

  final String name, phoneDigits, relationship, role;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final rel = relationshipLabel(relationship);
    final phone = phoneDigits.length == 10
        ? '0${phoneDigits.substring(0, 3)} ${phoneDigits.substring(3, 6)} ${phoneDigits.substring(6)}'
        : phoneDigits;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.color.outline),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$name · $rel', style: context.typo.bodyMedium.copyWith(fontWeight: AppFontWeights.semiBold)),
            const Gap(3),
            Text('$phone · $role', style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
          ]),
        ),
        TextButton(onPressed: onChange, style: _compactTextButton, child: Text(l10n.change)),
      ]),
    );
  }
}

class _TrustedPersonFields extends StatelessWidget {
  const _TrustedPersonFields({
    required this.name,
    required this.phone,
    required this.relationship,
    this.onDone,
  });

  final TextEditingController name;
  final TextEditingController phone;
  final ValueNotifier<String> relationship;

  /// Set once the details are complete; folds the fields into the summary card.
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.trustedPerson, style: context.typo.titleSmall),
        const Gap(10),
        CustomTextFormField(
          controller: name,
          labelText: l10n.theirFullName,
          textCapitalization: TextCapitalization.words,
        ),
        const Gap(10),
        CustomTextFormField(
          controller: phone,
          labelText: l10n.theirNigerianNumber,
          textInputType: TextInputType.phone,
          prefixIcon: const Text('  🇳🇬 +234  '),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(13),
          ],
        ),
        const Gap(10),
        Text(l10n.relationship, style: context.typo.bodySmall),
        const Gap(6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final entry in [
              ('PARENT', tr.parent),
              ('SIBLING', tr.sibling),
              ('FRIEND', tr.friend),
              ('OTHER', tr.issueReasonOther),
            ])
              ChoiceChip(
                label: Text(entry.$2),
                selected: relationship.value == entry.$1,
                onSelected: (_) => relationship.value = entry.$1,
                showCheckmark: false,
              ),
          ],
        ),
        if (onDone != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: onDone, style: _compactTextButton, child: Text(l10n.done)),
          ),
      ],
    );
  }
}

/// The deal details already entered, so Ava's draft uses the real amount instead of "[TO BE AGREED]".
String _dealFacts(CreateAgreementFormData? f, AgreementType type) {
  if (f == null) return '';
  final amount = double.tryParse(f.amount);
  return [
    type.isSend ? 'The customer is the buyer.' : 'The customer is the seller.',
    if (amount != null && amount > 0) 'Amount: NGN ${amount.toStringAsFixed(amount % 1 == 0 ? 0 : 2)}.',
    if (f.category != null) 'Category: ${f.category!.label}.',
    if (f.category == .physicalGoods && f.goodsDestination != null)
      switch (f.goodsDestination!) {
        GoodsDestination.familyOrFriendInNigeria => 'Delivery: to family or a friend in Nigeria, who receives it and checks it for the buyer.',
        GoodsDestination.shippedAbroad => 'Delivery: shipped abroad by a tracked carrier; import duty is paid by the receiver.',
        GoodsDestination.deliveredInNigeria => 'Delivery: in Nigeria, to the buyer in person.',
      },
    if (f.category == .servicesWork && f.serviceLocation != null)
      f.serviceLocation == ServiceLocation.onSiteInNigeria
          ? 'Work: on site in Nigeria, checked stage by stage.'
          : 'Work: done remotely, delivered in the transaction chat.',
    if (f.trustedPerson?.name.isNotEmpty == true) 'Trusted person who checks it: ${f.trustedPerson!.name}.',
    if (f.releaseDate != null) 'Expected release date: ${f.releaseDate!.toIso8601String().substring(0, 10)}.',
    if (f.milestones?.isNotEmpty == true) 'Milestones: ${f.milestones!.map((m) => '${m.name} NGN ${m.amount.toStringAsFixed(0)}').join(', ')}.',
  ].join(' ');
}
