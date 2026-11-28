import 'package:cleer/domain/providers/activity/activity_provider.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/promo/promo_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreements/state/agreements_state.dart';
import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner.dart';
import 'package:cleer/ui/home/home/view_model/notification_permission_view_model.dart';
import 'package:cleer/ui/home/home/widgets/activity_bell_button.dart';
import 'package:cleer/ui/home/home/widgets/escrow_summary_card.dart';
import 'package:cleer/ui/home/home/widgets/notification_permission_bottom_sheet.dart';
import 'package:cleer/ui/home/home/widgets/promo_cards.dart';
import 'package:cleer/ui/home/home/widgets/quick_actions_section.dart';
import 'package:cleer/ui/home/home/widgets/setup_checklist_card.dart';
import 'package:cleer/ui/home/home/widgets/trust_score_explainer_sheet.dart';
import 'package:cleer/ui/kyc/widgets/legacy_nin_banner.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/storefront/widgets/find_product_bar.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/generated/assets.gen.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/activity_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Home, laid out like the prototype: greeting header, protected-funds card,
/// start-a-transaction, needs-your-action, then setup checklist or recent activity.
class HomeScreen extends HookConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final viewModel = ref.read(notificationPermissionViewModelProvider.notifier);
        final shouldShow = await viewModel.checkAndShowNudge();
        if (shouldShow && context.mounted) NotificationPermissionBottomSheet.show(context);
      });
      return null;
    }, const []);

    final guest = ref.watch(guestModeProvider);
    final user = ref.watch(userProfileProvider).value;
    final ongoingState = ref.watch(userOngoingAgreementsProvider);
    final needsAction = ref.watch(needsActionAgreementsProvider);
    final awaiting = ref.watch(awaitingOtherPartyAgreementsProvider);
    void openAgreements(OngoingAgreementFilter filter) {
      ref.read(agreementsViewModelProvider.notifier).openWithFilter(filter);
      AgreementsRoute().go(context);
    }
    final protectedState = ref.watch(currentlyProtectedAmountProvider);
    final activityState = ref.watch(userActivitiesProvider);
    final activities = activityState.value?.items ?? const <Activity>[];
    final eligibility = ref.watch(storefrontEligibilityProvider).value;
    final completed = eligibility?.completedCount ?? 0;
    final isLoading = (ongoingState.isLoading && !ongoingState.isReloading) ||
        (protectedState.isLoading && !protectedState.isReloading);
    final isNewUser = !isLoading && (ongoingState.value?.isEmpty ?? true) && completed == 0 && activities.isEmpty;
    final level = levelSpecs.lastWhere((s) => completed >= s.threshold, orElse: () => levelSpecs.first);
    final tier = ref.watch(accountLimitProvider).value?.tier;
    final legacyGate = !guest && tier == KycTier.phone && (ref.watch(accountLimitProvider).value?.used ?? 0) >= 10000;
    // The real score, or none while it loads or if it can't be read: never a stand-in number.
    final score = eligibility?.trustScore;
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? tr.goodMorning : hour < 17 ? tr.goodAfternoon : tr.goodEvening;
    final name = (user?.firstName ?? '').isEmpty ? tr.guest : user!.firstName;
    final initials = [user?.firstName, user?.lastName]
        .where((s) => s != null && s.isNotEmpty)
        .map((s) => s![0].toUpperCase())
        .join();

    void openTrust() => TrustScoreExplainerSheet.show(
          context,
          factors: TrustScoreFactors(
            score: score ?? -1,
            completedAgreements: completed,
            disputesLost: eligibility?.lostDisputes ?? 0,
            isPhoneVerified: true,
            isEmailVerified: user?.isEmailVerified == true,
          ),
        );

    Future<void> refresh() async {
      ref.invalidate(userProfileProvider);
      ref.invalidate(userOngoingAgreementsProvider);
      ref.invalidate(userActivitiesProvider);
      ref.invalidate(storefrontEligibilityProvider);
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          const AppOfflineBanner(isFullWidth: true),
          if (guest) const GuestBanner(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: refresh,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                    children: [
                      _Header(
                        greeting: greeting,
                        name: name,
                        initials: initials.isEmpty ? '·' : initials,
                        onProfile: () => ProfileRoute().go(context),
                      ),
                      const Gap(20),
                      const FindProductBar(),
                      const Gap(20),
                      if (legacyGate) ...[
                        const LegacyNinBanner(),
                        const Gap(20),
                      ],
                      EscrowSummaryCard(
                        currentlyProtectedAmount: protectedState.value ?? 0,
                        trustScore: score,
                        needsActionCount: needsAction.length,
                        awaitingOtherPartyCount: awaiting.length,
                        isNewAccount: isNewUser,
                        isLoading: isLoading,
                        hasError: ongoingState.hasError || protectedState.hasError,
                        levelName: isNewUser ? null : level.name,
                        onNeedsActionTap: () => openAgreements(OngoingAgreementFilter.needsAction),
                        onAwaitingTap: () => openAgreements(OngoingAgreementFilter.awaitingOtherParty),
                        onTrustScoreTap: openTrust,
                        onWalletTap: () => WalletRoute().push(context),
                        onLevelTap: () => LevelsRoute().push(context),
                      ),
                      const Gap(20),
                      if (user != null && ref.watch(activePromoProvider).value != null && !(ref.watch(promoDismissedProvider) && ref.watch(activePromoProvider).value!.kind != PromoKind.firstTransactionFree)) ...[
                        const PromoCard(),
                        const Gap(20),
                      ],
                      const QuickActionsSection(),
                      const Gap(20),
                      if (needsAction.isNotEmpty) ...[
                        _SectionTitle(
                          title: tr.needsYourActionTitle,
                          count: needsAction.length,
                          action: tr.viewAllLower,
                          onAction: () => openAgreements(OngoingAgreementFilter.needsAction),
                        ),
                        const Gap(12),
                        _Card(children: [
                          for (final a in needsAction.take(2)) _AlertRow(agreement: a, me: user?.id),
                        ]),
                        const Gap(20),
                      ],
                      if (isNewUser) ...[
                        const SetupChecklistCard(),
                        const Gap(12),
                        const _NoActivity(),
                      ] else ...[
                        _SectionTitle(
                          title: tr.recentActivityTitle,
                          action: tr.seeAll,
                          onAction: () => const ActivityTimelineRoute().push(context),
                        ),
                        const Gap(12),
                        if (activityState.isLoading && activities.isEmpty) const Center(child: CircularProgressIndicator())
                        else if (activityState.hasError) TextButton(onPressed: () => ref.invalidate(userActivitiesProvider), child: Text(tr.retryActivity))
                        else if (activities.isEmpty)
                          const _NoActivity()
                        else
                          _Card(children: [
                            for (final a in activities.take(3))
                              _ActivityRow(activity: a, onTap: a.id == null ? null : () => ActivityDetailRoute(id: a.id!).push(context)),
                          ]),
                      ],
                      const Gap(20),
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 13, color: Color(0xFF3B935C)),
                        const Gap(6),
                        Text('Protected by Cleer ·', style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: const Color(0xFF848784))),
                        const Gap(6),
                        GestureDetector(
                          onTap: openTrust,
                          child: Text('How it works',
                              style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, fontWeight: FontWeight.w600, color: const Color(0xFF365287))),
                        ),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.greeting, required this.name, required this.initials, required this.onProfile});
  final String greeting, name, initials;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: InkWell(
            onTap: onProfile,
            borderRadius: BorderRadius.circular(24),
            child: Row(children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: const Color(0xFFC0DFFF),
                child: Text(initials,
                    style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: const Color(0xFF030551))),
              ),
              const Gap(12),
              Flexible(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(greeting, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.3, color: const Color(0xFF6D716D))),
                  const Gap(1),
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typo.bodyMedium.copyWith(
                          fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -.18, height: 1.3, color: const Color(0xFF1C211C))),
                ]),
              ),
            ]),
          ),
        ),
        const ActivityBellButton(),
      ]);
}


class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.count, this.action, this.onAction});
  final String title;
  final int? count;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(children: [
        Text(title, style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: const Color(0xFF1C211C))),
        if (count != null) ...[
          const Gap(8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(color: const Color(0xFFEEFDF3), borderRadius: BorderRadius.circular(10)),
            child: Text('$count',
                style: context.typo.labelSmall.copyWith(color: const Color(0xFF005833), fontSize: 11, fontWeight: FontWeight.w600, height: 1.3)),
          ),
        ],
        const Spacer(),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Text(action!, style: context.typo.bodySmall.copyWith(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: const Color(0xFF365287))),
          ),
      ]);
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: context.color.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE6E8EB)),
        ),
        child: Column(children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, color: Color(0xFFF0F1F3)),
            c,
          ],
        ]),
      );
}

class _AlertRow extends StatelessWidget {
  const _AlertRow({required this.agreement, required this.me});
  final Agreement agreement;
  final String? me;

  @override
  Widget build(BuildContext context) {
    final a = agreement;
    final isBuyer = (a.senderId ?? a.sender?.id) == me;
    final name = (isBuyer ? a.recipientName : a.senderName) ?? (isBuyer ? a.recipient?.fullName : a.sender?.fullName) ?? (isBuyer ? 'Seller' : 'Buyer');
    final release = a.status == AgreementStatus.readyForRelease;
    // A deal the buyer started themselves (a shop purchase, for one) is theirs to pay, not a request from the seller.
    final ownPurchase = !release && isBuyer && a.status == AgreementStatus.awaitingFunding && (a.initiatorId ?? a.initiator?.id) == me;
    final item = a.description.split(':').first;
    final head = release
        ? tr.deliveredYour(name, a.description.split(',').first)
        : ownPurchase
            ? 'Pay ${naira(a.amount)} to $name'
            : tr.requestedAmount(name, naira(a.amount));
    final sub = release
        ? tr.confirmReceiptToRelease(naira(a.amount))
        : ownPurchase
            ? 'Pay for “$item” to lock it in escrow'
            : a.category.isService
                ? tr.fundToStartWork(item)
                : 'Pay for “$item” to lock it in escrow';
    return InkWell(
      onTap: () => AgreementDetailsRoute(id: a.id!).push(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: const Color(0xFFEBF1FC), borderRadius: BorderRadius.circular(12)),
            child: Center(child: Assets.images.handshake.image(width: 24)),
          ),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(head,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: const Color(0xFF1C211C))),
              const Gap(2),
              Text(sub,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: const Color(0xFF6D716D))),
            ]),
          ),
          const Gap(12),
          Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xFF030551), borderRadius: BorderRadius.circular(15)),
            child: Text(tr.review, style: context.typo.labelSmall.copyWith(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600, height: 1.3)),
          ),
        ]),
      ),
    );
  }
}

/// One line of recent activity: what happened, its kind and time, and the amount on the right.
class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.activity, this.onTap});
  final Activity activity;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final a = activity;
    final (Color bg, Widget icon) = switch (a.type) {
      ActivityType.agreement => (const Color(0xFFEBF1FC), Assets.images.handshake.image(width: 22)),
      ActivityType.payment => (const Color(0xFFEEFDF3), const PhosphorIcon(PhosphorIconsDuotone.moneyWavy, size: 20, color: Color(0xFF005833))),
      ActivityType.delivery => (const Color(0xFFFDF0E3), const PhosphorIcon(PhosphorIconsDuotone.truck, size: 20, color: Color(0xFF7A4A12))),
      ActivityType.dispute => (const Color(0xFFFBEEF2), const PhosphorIcon(PhosphorIconsDuotone.flag, size: 20, color: Color(0xFF9F1B1D))),
    };
    final time = ActivityCard(activity: a).formatTime(a.createdAt);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
            child: Center(child: icon),
          ),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.supportingText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w500, height: 1.3, color: const Color(0xFF1C211C))),
              const Gap(2),
              Text(time.isEmpty ? a.heading : '${a.heading} · $time',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: const Color(0xFF6D716D))),
            ]),
          ),
          if (a.formattedAmount != null) ...[
            const Gap(12),
            Text(a.formattedAmount!,
                style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: const Color(0xFF1C211C))),
          ],
        ]),
      ),
    );
  }
}

class _NoActivity extends StatelessWidget {
  const _NoActivity();

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE6E8EB)),
        ),
        child: Column(children: [
          const PhosphorIcon(PhosphorIconsDuotone.clockCounterClockwise, size: 24, color: Color(0xFF8799BB)),
          const Gap(4),
          Text(tr.noActivityYet, style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: const Color(0xFF1C211C))),
          const Gap(4),
          Text('Your first transaction will show up here.',
              textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: const Color(0xFF6D716D))),
        ]),
      );
}
