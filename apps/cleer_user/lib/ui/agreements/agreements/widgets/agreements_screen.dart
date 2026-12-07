import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/agreements/agreements/widgets/completed_agreements_view.dart';
import 'package:cleer/ui/agreements/agreements/widgets/ongoing_agreements_view.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer/ui/core/widgets/user_profile_pill.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreements/widgets/agreement_search_field.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

class AgreementsScreen extends HookConsumerWidget {
  const AgreementsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final user = ref.watch(userProfileProvider).value;

    final initialTabIndex = ref
        .read(agreementsViewModelProvider)
        .selectedTabIndex;

    final tabController = useTabController(
      initialLength: 2,
      initialIndex: initialTabIndex,
    );

    useEffect(() {
      void handleTabChange() {
        final currentRiverpodIndex = ref
            .read(agreementsViewModelProvider)
            .selectedTabIndex;

        if (tabController.index != currentRiverpodIndex) {
          ref
              .read(agreementsViewModelProvider.notifier)
              .setTabIndex(tabController.index);
        }
      }

      tabController.addListener(handleTabChange);
      return () => tabController.removeListener(handleTabChange);
    }, [tabController]);

    ref.listen(
      agreementsViewModelProvider.select((state) => state.selectedTabIndex),
      (previous, next) {
        if (tabController.index != next) {
          tabController.animateTo(next);
        }
      },
    );

    return AppOfflineBannerWrapper(
      child: Scaffold(
      appBar: AppBar(
        titleSpacing: context.isMobile
            ? Dimens.of(context).paddingScreenHorizontal
            : Dimens.size.s0,
        titleTextStyle: context.typo.headlineSmall,
        title: context.isMobile
            ? SizedBox(
                height: Dimens.size.s54,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(child: Text(l10n.agreements, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: -.56, height: 1.3, color: AppColors.grey1000))),
                  Material(
                    color: AppColors.secondary,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => CreateAgreementRoute(type: AgreementType.send).go(context),
                      child: const SizedBox(width: 40, height: 40, child: Center(child: PhosphorIcon(PhosphorIconsBold.plus, size: 20, color: AppColors.primary))),
                    ),
                  ),
                ]),
              )
            : Container(
                width: double.infinity,
                height: Dimens.size.s72,
                padding: Dimens.of(context).edgeInsetsScreenHorizontal,
                alignment: .centerLeft,
                decoration: BoxDecoration(
                  border: .all(color: context.color.outline),
                ),
                child: Row(
                  mainAxisAlignment: .spaceBetween,
                  children: [
                    Text(l10n.agreements),
                    UserProfilePill(
                      profile: user,
                      // onTap: () => ProfileRoute().go(context),
                    ),
                  ],
                ),
              ),
        toolbarHeight: context.isMobile ? Dimens.size.s70 : Dimens.size.s72,
      ),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            PinnedHeaderSliver(
              child: Container(
                color: context.color.background,
                alignment: Alignment.centerLeft,
                padding: Dimens.of(context).edgeInsetsScreenHorizontal.copyWith(
                  top: context.isMobile
                      ? Dimens.padding.p4
                      : Dimens.padding.p32,
                  bottom: Dimens.padding.p4,
                ),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // One search box for both tabs (prototype): it searches ongoing, and every closed page on Completed.
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(constraints: BoxConstraints(maxWidth: context.isMobile ? double.infinity : 420), child: const AgreementSearchField()),
                  ),
                  const SizedBox(height: 16),
                  _TabBar(controller: tabController, l10n: l10n),
                ]),
              ),
            ),
            SliverFillRemaining(
              child: Padding(
                padding: Dimens.of(context).edgeInsetsScreenHorizontal.copyWith(
                  bottom: MediaQuery.of(context).padding.bottom,
                ),
                child: TabBarView(
                  controller: tabController,
                  children: const [
                    OngoingAgreementsView(),
                    CompletedAgreementsView(),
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
}

class _TabBar extends ConsumerWidget {
  const _TabBar({required this.l10n, required this.controller});

  final AppLocalizations l10n;
  final TabController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userOngoingAgreementsState = ref.watch(userOngoingAgreementsProvider);
    final userCompletedAgreementsState = ref.watch(userCompletedAgreementsProvider);

    final ongoingAgreements = userOngoingAgreementsState.value;
    final completedAgreements = userCompletedAgreementsState.value?.items;
    final hasMoreCompleted = userCompletedAgreementsState.value?.hasNextPage == true;

    Widget count(String n) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(10)),
          child: Text(n, style: const TextStyle(fontSize: 11, height: 18 / 11, color: Colors.white)),
        );
    return Container(
      height: 44,
      width: context.isDesktop ? 357 : double.infinity,
      decoration: BoxDecoration(color: AppColors.grayComponent, borderRadius: BorderRadius.circular(10)),
      child: TabBar(
        controller: controller,
        dividerColor: Colors.transparent,
        indicator: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          color: Colors.white,
          boxShadow: const [BoxShadow(color: AppColors.blackA08, blurRadius: 2, offset: Offset(0, 1))],
        ),
        splashBorderRadius: BorderRadius.circular(7),
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorWeight: Dimens.size.s0,
        indicatorPadding: const EdgeInsets.all(4),
        padding: EdgeInsets.zero,
        labelPadding: EdgeInsets.zero,
        labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.secondary),
        unselectedLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.grey600),
        tabs: [
          Tab(
            child: Row(
              mainAxisSize: .min,
              children: [
                Text(l10n.ongoing),
                if (ongoingAgreements != null &&
                    ongoingAgreements.isNotEmpty) ...[
                  Gap(Dimens.spacing.sp6),
                  count(ongoingAgreements.length.toString()),
                ],
              ],
            ),
          ),Tab(
            child: Row(
              mainAxisSize: .min,
              children: [
                Text(l10n.completed),
                if (completedAgreements != null &&
                    completedAgreements.isNotEmpty) ...[
                  Gap(Dimens.spacing.sp6),
                  count('${completedAgreements.length}${hasMoreCompleted ? '+' : ''}'),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
