import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreements/state/agreements_state.dart';
import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/agreements/agreements/widgets/agreement_card.dart';
import 'package:cleer/ui/agreements/agreements/widgets/agreement_card_skeleton_list.dart';
import 'package:cleer/ui/core/extensions/error_ui_extensions.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

class OngoingAgreementsView extends ConsumerWidget {
  const OngoingAgreementsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final ongoingAgreementsState = ref.watch(userOngoingAgreementsProvider);
    final filteredState = ref.watch(agreementsScreenListProvider);

    return Column(
      children: [
        // Only show search and filters if we have actual data in the base list
        if (ongoingAgreementsState.value?.isNotEmpty == true) ...[
          const _OngoingFiltersRow(),
        ],

        Expanded(
          child: filteredState.when(
            skipLoadingOnReload: true,
            data: (filteredOngoingAgreements) {
              // 1. If the base user list is entirely empty, show the main empty state
              if (ongoingAgreementsState.value?.isEmpty == true) {
                return AppEmptyState(
                  // Prototype: 72px pale-blue disc with a 34px duotone handshake.
                  icon: Container(
                    width: 72,
                    height: 72,
                    decoration: const BoxDecoration(
                      color: AppColors.brandTint,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: const PhosphorIcon(
                      PhosphorIconsDuotone.handshake,
                      size: 34,
                      color: AppColors.brandDeep,
                    ),
                  ),
                  title: l10n.noAgreementsHereYet,
                  iconBottomSpacing: 8,
                  subtitle: RichText(
                    text: TextSpan(
                      style: context.typo.bodyMedium.copyWith(
                        color: context.color.grey800,
                      ),
                      children: [
                        TextSpan(
                          text: l10n.sendFunds,
                          style: context.typo.bodyLink.copyWith(
                            color: AppColors.brandDeep,
                            decorationColor: AppColors.brandDeep,
                          ),
                          recognizer: TapGestureRecognizer()
                            ..onTap = () =>
                                CreateAgreementRoute(type: .send).go(context),
                        ),
                        const TextSpan(text: ' '),
                        TextSpan(text: l10n.or),
                        const TextSpan(text: ' '),
                        TextSpan(
                          text: l10n.requestPayment,
                          style: context.typo.bodyLink.copyWith(
                            color: AppColors.brandDeep,
                            decorationColor: AppColors.brandDeep,
                          ),
                          recognizer: TapGestureRecognizer()
                            ..onTap = () => CreateAgreementRoute(
                              type: .request,
                            ).go(context),
                        ),
                      ],
                    ),
                  ),
                );
              }

              // 2. If the base list has data, but the current filter result is empty
              if (filteredOngoingAgreements.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.only(top: 48),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Text(tr.agreementsNothingHere, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
                  ),
                );
              }

              // 3. Render the lists
              return ResponsiveLayout(
                mobile: ListView.separated(
                  padding: const EdgeInsets.only(top: 16, bottom: 24),
                  itemBuilder: (BuildContext context, int index) {
                    final agreement = filteredOngoingAgreements[index];
                    return AgreementCard(
                      isLast: index == (filteredOngoingAgreements.length - 1),
                      agreement: agreement,
                    );
                  },
                  separatorBuilder: (BuildContext context, int index) {
                    return const SizedBox(height: 8);
                  },
                  itemCount: filteredOngoingAgreements.length,
                ),
                desktop: LayoutBuilder(
                  builder: (context, constraints) {
                    final spacing = Dimens.spacing.sp20;
                    const maxExtent = 450.0;

                    int crossAxisCount =
                        (constraints.maxWidth / (maxExtent + spacing)).floor();
                    if (crossAxisCount < 2) crossAxisCount = 2;

                    final itemWidth =
                        (constraints.maxWidth -
                            (spacing * (crossAxisCount - 1))) /
                        crossAxisCount;

                    return SingleChildScrollView(
                      padding: EdgeInsets.only(
                        top: Dimens.padding.p24,
                        bottom: Dimens.padding.p32,
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.start,
                          crossAxisAlignment: WrapCrossAlignment.start,
                          spacing: spacing,
                          runSpacing: spacing,
                          children: filteredOngoingAgreements.map((agreement) {
                            return SizedBox(
                              width: itemWidth,
                              child: AgreementCard(
                                agreement: agreement,
                                isLast: true,
                                useCardStyle: true,
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
            // Properly map the loading state to your skeleton UI
            loading: () => Padding(
              padding: EdgeInsets.only(top: Dimens.padding.p24),
              child: const AgreementCardSkeletonList(),
            ),
            // Properly map the error state to your gorgeous Error UI extension
            error: (error, stack) => error.toErrorState(
              ref,
              onRetry: () {
                // If the user profile failed, we must refresh it first.
                // Otherwise, just refreshing this list won't work because it depends on the user.
                if (ref.read(userProfileProvider).hasError) {
                  ref.invalidate(userProfileProvider);
                } else {
                  ref.invalidate(userOngoingAgreementsProvider);
                }
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _OngoingFiltersRow extends ConsumerWidget {
  const _OngoingFiltersRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final currentFilter = ref.watch(
      agreementsViewModelProvider.select((state) => state.ongoingFilter),
    );
    final needsActionCount = ref.watch(
      needsActionAgreementsProvider.select((agreements) => agreements.length),
    );
    final awaitingCount = ref.watch(awaitingOtherPartyAgreementsProvider.select((agreements) => agreements.length));
    const shown = [OngoingAgreementFilter.all, OngoingAgreementFilter.needsAction, OngoingAgreementFilter.sending, OngoingAgreementFilter.receiving];
    // A filter opened from Home that has no chip of its own (Awaiting others) still shows, so the list never looks
    // filtered for no reason, and it can be cleared.
    final extra = shown.contains(currentFilter) ? null : currentFilter;
    return Container(
      color: context.color.background,
      child: Align(
        alignment: .centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            // The prototype's four filters. The view model still supports the others.
            for (final filter in shown)
              Builder(builder: (context) {
                final isSelected = filter == currentFilter;
                final label = switch (filter) {
                  OngoingAgreementFilter.needsAction => needsActionCount > 0 ? '${tr.agreementsNeedsAction} · $needsActionCount' : tr.agreementsNeedsAction,
                  OngoingAgreementFilter.sending => l10n.sending,
                  OngoingAgreementFilter.receiving => l10n.receiving,
                  _ => l10n.all,
                };
                return Material(
                  color: isSelected ? AppColors.brandTint : Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: isSelected ? AppColors.brandDeep : AppColors.outline, width: isSelected ? 1.5 : 1)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => ref.read(agreementsViewModelProvider.notifier).setFilter(filter),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      child: Text(label, style: TextStyle(fontSize: 13, height: 1.3, color: isSelected ? AppColors.brandDeep : AppColors.grey800, fontWeight: isSelected ? FontWeight.w700 : FontWeight.w400)),
                    ),
                  ),
                );
              }),
            if (extra != null)
              Material(
                key: const ValueKey('activeFilterChip'),
                color: AppColors.brandTint,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AppColors.brandDeep, width: 1.5)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => ref.read(agreementsViewModelProvider.notifier).setFilter(OngoingAgreementFilter.all),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 5, 8, 5),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                        switch (extra) {
                          OngoingAgreementFilter.awaitingOtherParty => '${tr.awaitingOthers} · $awaitingCount',
                          OngoingAgreementFilter.disputed => tr.inDispute9b98a,
                          _ => l10n.all,
                        },
                        style: const TextStyle(fontSize: 13, height: 1.3, color: AppColors.brandDeep, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(width: 4),
                      Semantics(label: tr.clearFilter, child: const Icon(Icons.close, size: 14, color: AppColors.brandDeep)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
