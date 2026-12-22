import 'package:cleer/ui/core/widgets/contact_pick_button.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart' show createCourierProvider;
import 'package:cleer/ui/storefront/widgets/courier_tiles.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/perishable_toggle_tile.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/fee_breakdown_card.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' hide naira;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

class AgreementReviewStep extends HookConsumerWidget {
  const AgreementReviewStep({super.key, required this.type});

  final AgreementType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(connectionStatusProvider).maybeWhen(data: (status) => status.isDisconnected, orElse: () => false);
    final l10n = AppLocalizations.of(context)!;

    final state = ref.watch(createAgreementViewModelProvider(type));
    final viewModel = ref.read(createAgreementViewModelProvider(type).notifier);
    final formData = state.value?.formData;

    final isExpanded = useState(true);

    String? accountName = type == .send
        ? formData?.recipientResolution?.accountName
        : formData?.payoutDestination?.accountName;
    String? bankName = type == .send
        ? formData?.recipientBank?.name
        : formData?.payoutDestination?.bankName;
    final byPhone = type == .send && !(formData?.payToBank ?? false);
    if (byPhone) {
      final again = ref.read(createAgreementViewModelProvider(type).notifier).prefill;
      accountName = (formData?.invitedPhone ?? '').isEmpty && again?.againOf != null ? again!.againName : formData?.invitedPhone;
      bankName = tr.chosenByRecipient;
    }
    String? accountNumber = byPhone
        ? '—'
        : type == .send
        ? formData?.recipientAccountNumber
        : formData?.payoutDestination?.accountNumber;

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
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: Dimens.mobile.edgeInsetsScreenHorizontal,
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Gap(
                    formData?.disbursementType == .milestones
                        ? Dimens.spacing.sp5
                        : Dimens.spacing.sp12,
                  ),
                  if (formData?.disbursementType == .milestones)
                    Container(
                      margin: .only(bottom: Dimens.padding.p40),
                      color: context.color.transparent,
                      child: ExpansionTile(
                        initiallyExpanded: true,
                        onExpansionChanged: (value) => isExpanded.value = value,
                        trailing: PhosphorIcon(
                          isExpanded.value
                              ? PhosphorIconsRegular.caretUp
                              : PhosphorIconsRegular.caretDown,
                          size: Dimens.size.s16,
                          color: AppColors.brandDeep,
                        ),
                        tilePadding: .zero,
                        minTileHeight: 0,
                        visualDensity: .comfortable,
                        childrenPadding: .zero,
                        collapsedShape: Border(
                          bottom: BorderSide(color: context.color.outline),
                        ),
                        shape: Border(),
                        title: Text(
                          l10n.milestoneBreakdown,
                          style: context.typo.labelSmall.copyWith(
                            color: context.color.grey600,
                          ),
                        ),
                        children: List.generate(
                          formData?.milestones?.length ?? 0,
                          (int index) {
                            final milestone = formData?.milestones?[index];
                            if (milestone == null) {
                              return const SizedBox.shrink();
                            }
                            return Container(
                              decoration: BoxDecoration(
                                border: Border(
                                  top: index == 0
                                      ? BorderSide(
                                          color: context.color.black.withValues(
                                            alpha: .10,
                                          ),
                                        )
                                      : .none,
                                ),
                              ),
                              padding: .only(top: Dimens.padding.p12),
                              child: Row(
                                children: [
                                  Container(
                                    width: Dimens.size.s16,
                                    height: Dimens.size.s16,
                                    decoration: BoxDecoration(
                                      shape: .circle,
                                      color: context.color.transparent,
                                      border: .all(
                                        color: context.color.outline,
                                      ),
                                    ),
                                  ),
                                  Gap(Dimens.spacing.sp8),
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: .min,
                                      crossAxisAlignment: .start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: .spaceBetween,
                                          children: [
                                            Text(
                                              l10n.milestoneCount(index + 1),
                                              style: context.typo.bodyMedium
                                                  .copyWith(
                                                    fontWeight:
                                                        AppFontWeights.regular,
                                                    color:
                                                        context.color.grey600,
                                                  ),
                                            ),
                                            Gap(Dimens.spacing.sp24),
                                            Text(
                                              _shortDate(milestone.releaseDate!),
                                              style: context.typo.bodySmall
                                                  .copyWith(
                                                    color:
                                                        context.color.grey600,
                                                  ),
                                            ),
                                          ],
                                        ),
                                        Gap(Dimens.spacing.sp2),
                                        Row(
                                          mainAxisAlignment: .spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                milestone.name,
                                                style: context.typo.bodyMedium
                                                    .copyWith(
                                                      fontWeight: AppFontWeights
                                                          .regular,
                                                    ),
                                                overflow: .ellipsis,
                                              ),
                                            ),
                                            Gap(Dimens.spacing.sp24),
                                            Text(
                                              naira(milestone.amount),
                                              style: context.typo.labelMedium,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  // Prototype summary: white card, one row per fact.
                  if (formData != null)
                    Container(
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.outline)),
                      child: Column(children: [
                        for (final (i, r) in <(String, String)>[
                          (type == .send ? tr.reviewSendingTo : tr.reviewRequestingFrom, accountName ?? ''),
                          if (!byPhone) (tr.reviewBank, [bankName, accountNumber].where((x) => x != null && x.isNotEmpty).join(' · ')),
                          (l10n.category, formData.category == null ? '' : formData.category!.label[0] + formData.category!.label.substring(1).toLowerCase()),
                          if (formData.category == .physicalGoods && formData.goodsDestination != null)
                            (l10n.delivered, switch (formData.goodsDestination!) {
                              GoodsDestination.familyOrFriendInNigeria => _checker(l10n, formData.trustedPerson),
                              GoodsDestination.shippedAbroad => l10n.abroadTo(formData.dropoff?['city'] ?? ''),
                              GoodsDestination.deliveredInNigeria => l10n.inNigeriaToYou,
                            }),
                          if (formData.category == .servicesWork && formData.serviceLocation != null)
                            (l10n.workLocation, formData.serviceLocation == ServiceLocation.onSiteInNigeria
                                ? l10n.onSiteCheckedBy(_firstName(l10n, formData.trustedPerson))
                                : l10n.doneRemotely),
                          (tr.reviewFor, formData.description),
                          (tr.reviewRelease, formData.disbursementType == .milestones ? tr.reviewInStages : tr.reviewOneTime),
                          if (formData.disbursementType == .oneTime && formData.releaseDate != null) (tr.reviewExpected, _shortDate(formData.releaseDate!)),
                        ].indexed)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: AppColors.surfaceSoft))),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(r.$1, style: const TextStyle(fontSize: 13, height: 1.3, color: AppColors.grey600)),
                              const Gap(12),
                              Expanded(child: Text(r.$2, textAlign: TextAlign.end, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.3, color: AppColors.grey1000))),
                            ]),
                          ),
                      ]),
                    ),
                    if (formData != null && (double.tryParse(formData.amount) ?? 0) > 0) ...[
                      const Gap(16),
                      FeeBreakdownCard(
                        amount: double.parse(formData.amount),
                        counterpartyName: formData.recipientResolution?.accountName ?? (type == AgreementType.request ? 'Buyer' : 'Seller'),
                        bearer: FeeBearer.values.firstWhere((b) => b.name.toUpperCase() == formData.feeBearer, orElse: () => FeeBearer.sender),
                        onBearerChanged: (b) => viewModel.onFormChanged(formData.copyWith(feeBearer: b.name.toUpperCase())),
                        isRequest: type == AgreementType.request,
                        delivery: ref.watch(createCourierProvider)?.quote?.total ?? 0,
                      ),
                      // The seller says where a courier collects from. On the buyer's deal the seller prices delivery to the
                      // address given on the last step when they accept, and the buyer sees the total before paying.
                      if (formData.category == AgreementCategory.physicalGoods && formData.disbursementType == DisbursementType.oneTime &&
                          type == AgreementType.request) ...[
                        const Gap(12),
                        CreateCourierTile(isBuyer: false, itemTotal: double.parse(formData.amount), recipientPhone: null),
                      ],
                      if (formData.category == AgreementCategory.physicalGoods && formData.disbursementType == DisbursementType.oneTime &&
                          type != AgreementType.request && formData.dropoff != null) ...[
                        const Gap(12),
                        // The seller's phone number is known and the parcel stays in Nigeria: the buyer can pick the
                        // courier now and see the whole total before sending. Otherwise (or if they skip it) the seller
                        // chooses on accepting and the buyer agrees to the total before paying.
                        if (formData.goodsDestination != GoodsDestination.shippedAbroad && lockPhoneE164(formData.invitedPhone) != null)
                          CreateCourierTile(isBuyer: true, itemTotal: double.parse(formData.amount), recipientPhone: lockPhoneE164(formData.invitedPhone),
                              dropoff: formData.dropoff, feeBearer: formData.feeBearer)
                        else
                          _SellerPricesDeliveryNote(abroad: formData.goodsDestination == GoodsDestination.shippedAbroad),
                      ],
                      if (formData.category == AgreementCategory.physicalGoods) ...[
                        const Gap(12),
                        PerishableToggleTile(
                          value: formData.isPerishable,
                          onChanged: (v) => viewModel.onFormChanged(formData.copyWith(isPerishable: v)),
                        ),
                      ],
                      Gap(Dimens.spacing.sp16),
                      if (!byPhone) LockPhoneField(
                        initial: formData.invitedPhone,
                        help: type == AgreementType.send ? l10n.lockLinkToPhoneHelpSend : l10n.lockLinkToPhoneHelp,
                        onChanged: (v) => viewModel.onFormChanged(formData.copyWith(invitedPhone: v)),
                      ),
                    ],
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
                    const Gap(16),
                    // Prototype: nothing that moves money starts offline. The amount is kept for when the connection returns.
                    if (offline) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: AppColors.surfaceSoft, border: Border.all(color: AppColors.outline), borderRadius: BorderRadius.circular(12)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(l10n.offlineCannotStartPayment, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w700)),
                          const Gap(3),
                          Text(l10n.offlineAmountKept, style: context.typo.bodySmall),
                        ]),
                      ),
                      const Gap(12),
                    ],
                    PrimaryButton(
                      onPressed: offline ? null : () async {
                        // v5 — account limit (₦50k / ₦1m / ₦20m lifetime). Server re-checks.
                        final amount = double.tryParse(formData?.amount ?? '') ?? 0;
                        if (!await ensureWithinLimit(context, ref, amount)) return;
                        final error = await viewModel.initiateAgreement();
                        if (error != null && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
                        }
                      },
                      // Nothing is paid here: the deal is created and its link shared; the buyer pays after the seller accepts.
                      child: Text(type == .send ? tr.createDeal : tr.sendRequest),
                    ),
                    Gap(Dimens.spacing.sp20),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Fri, 12 Dec"; the year is added only when it is not this year.
String _shortDate(DateTime d) => DateFormat(d.year == DateTime.now().year ? 'EEE, d MMM' : 'EEE, d MMM yyyy').format(d);

/// "To Folasade (Mum) · 0802 345 6789": who receives and checks it, as the review shows them.
String _checker(AppLocalizations l10n, TrustedPersonDraft? tp) {
  if (tp == null || tp.name.trim().isEmpty) return l10n.familyOrFriendNigeria;
  final d = tp.phone;
  final phone = d.length == 10 ? ' · 0${d.substring(0, 3)} ${d.substring(3, 6)} ${d.substring(6)}' : '';
  return '${l10n.toNamedPerson(tp.name.trim(), relationshipLabel(tp.relationship))}$phone';
}

String _firstName(AppLocalizations l10n, TrustedPersonDraft? tp) {
  final t = tp?.name.trim() ?? '';
  return t.isEmpty ? l10n.yourTrustedPersonCap : t.split(RegExp(r'\s+')).first;
}

/// On a buyer's deal the seller chooses the courier when they accept; the buyer sees the delivery price before paying.
class _SellerPricesDeliveryNote extends StatelessWidget {
  const _SellerPricesDeliveryNote({required this.abroad});
  final bool abroad;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.local_shipping_outlined, size: 20, color: AppColors.grey700),
        const Gap(10),
        Expanded(child: Text(abroad ? l10n.sellerPricesDeliveryAbroad : l10n.sellerPricesDelivery, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey800))),
      ]),
    );
  }
}


/// The optional "only this phone number can open the link" field, with the other person picked from contacts or typed.
class LockPhoneField extends HookWidget {
  const LockPhoneField({super.key, required this.initial, required this.help, required this.onChanged});
  final String initial, help;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final phone = useTextEditingController(text: initial);
    final problem = useState<String?>(null);
    return TextFormField(
      controller: phone,
      keyboardType: TextInputType.phone,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (v) => (v ?? '').trim().isEmpty || lockPhoneE164(v!) != null ? null : tr.lockPhoneInvalid,
      decoration: InputDecoration(
        labelText: tr.lockLinkToPhone,
        helperText: help,
        helperMaxLines: 2,
        errorMaxLines: 3,
        errorText: problem.value,
        suffixIcon: ContactPickButton(
          onPicked: (contact) {
            // This field takes a number from any country: someone abroad can be the other side.
            final picked = numberFromContact(contact, nigerianOnly: false);
            problem.value = picked.problem;
            if (picked.e164 == null) return;
            phone.text = picked.e164!;
            onChanged(picked.e164!);
          },
          onProblem: (message) => problem.value = message,
        ),
      ),
      onChanged: (v) {
        problem.value = null;
        onChanged(v);
      },
    );
  }
}
