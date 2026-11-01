import 'package:cleer/domain/providers/activity/activity_provider.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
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
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/activity_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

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
    final protectedState = ref.watch(currentlyProtectedAmountProvider);
    final activities = ref.watch(userActivitiesProvider).value?.items ?? const <Activity>[];
    final eligibility = ref.watch(storefrontEligibilityProvider).value;
    final completed = eligibility?.completedCount ?? 0;
    final isLoading = (ongoingState.isLoading && !ongoingState.isReloading) ||
        (protectedState.isLoading && !protectedState.isReloading);
    final isNewUser = !isLoading && (ongoingState.value?.isEmpty ?? true) && completed == 0;
    final level = levelSpecs.lastWhere((s) => completed >= s.threshold, orElse: () => levelSpecs.first);
    final tier = ref.watch(accountLimitProvider).value?.tier;
    final legacyGate = !guest && tier == KycTier.phone && !isNewUser;
    final score = eligibility?.trustScore ?? (isNewUser ? 0 : 70);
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
            score: score,
            completedAgreements: completed,
            onTimeReleaseRate: completed == 0 ? 1 : 1 - (eligibility?.lostDisputes ?? 0) / completed,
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
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    children: [
                      _Header(
                        greeting: greeting,
                        name: name,
                        initials: initials.isEmpty ? '·' : initials,
                        onProfile: () => ProfileRoute().go(context),
                      ),
                      const Gap(20),
                      if (legacyGate) ...[
                        _LegacyNinBanner(onTap: () => VerifyIdentityRoute().push(context)),
                        const Gap(16),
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
                        onNeedsActionTap: () => AgreementsRoute().go(context),
                        onAwaitingTap: () => AgreementsRoute().go(context),
                        onTrustScoreTap: openTrust,
                        onWalletTap: () => WalletRoute().push(context),
                        onLevelTap: () => LevelsRoute().push(context),
                      ),
                      const Gap(16),
                      if (user != null) ...[
                        PromoCard(firstName: user.firstName),
                        const Gap(16),
                      ],
                      const QuickActionsSection(),
                      const Gap(20),
                      if (needsAction.isNotEmpty) ...[
                        _SectionTitle(
                          title: tr.needsYourActionTitle,
                          count: needsAction.length,
                          action: tr.viewAllLower,
                          onAction: () => AgreementsRoute().go(context),
                        ),
                        const Gap(12),
                        _Card(children: [
                          for (final a in needsAction.take(2)) _AlertRow(agreement: a, me: user?.id),
                        ]),
                        const Gap(20),
                      ],
                      if (isNewUser) ...[
                        _SectionTitle(title: tr.finishSettingUp),
                        const Gap(12),
                        const SetupChecklistCard(),
                        const Gap(12),
                        _Card(children: [
                          Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(children: [
                              PhosphorIcon(PhosphorIcons.clockCounterClockwise(PhosphorIconsStyle.duotone),
                                  size: 28, color: context.color.secondary),
                              const Gap(6),
                              Text(tr.noActivityYet, style: context.typo.titleSmall),
                              Text(tr.yourFirstTransactionWillShowUpHere,
                                  style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                            ]),
                          ),
                        ]),
                      ] else ...[
                        _SectionTitle(
                          title: tr.recentActivityTitle,
                          action: tr.seeAll,
                          onAction: () => const ActivityTimelineRoute().push(context),
                        ),
                        const Gap(12),
                        if (activities.isEmpty)
                          _Card(children: [
                            Padding(
                              padding: const EdgeInsets.all(18),
                              child: Center(
                                child: Text(tr.noActivityYet, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
                              ),
                            ),
                          ])
                        else
                          _Card(children: [
                            for (final a in activities.take(3))
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: ActivityCard(activity: a),
                              ),
                          ]),
                      ],
                      const Gap(20),
                      Center(
                        child: Text.rich(
                          TextSpan(children: [
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: PhosphorIcon(PhosphorIcons.shieldCheck(PhosphorIconsStyle.fill),
                                  size: 14, color: context.color.grey500),
                            ),
                            const TextSpan(text: ' '),
                            TextSpan(text: tr.protectedByCleerEscrow),
                            TextSpan(
                              text: tr.howItWorks,
                              style: TextStyle(color: context.color.blue700, fontWeight: FontWeight.w600),
                              recognizer: null,
                            ),
                          ]),
                          style: context.typo.bodySmall.copyWith(color: context.color.grey500),
                        ),
                      ),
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
                backgroundColor: context.color.primaryBlueLight,
                child: Text(initials, style: context.typo.titleSmall.copyWith(color: context.color.secondary)),
              ),
              const Gap(12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(greeting, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                Text(name, style: context.typo.titleMedium),
              ]),
            ]),
          ),
        ),
        const ActivityBellButton(),
      ]);
}

class _LegacyNinBanner extends StatelessWidget {
  const _LegacyNinBanner({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: context.color.secondary,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: context.color.primary, borderRadius: BorderRadius.circular(12)),
                child: Center(
                  child: PhosphorIcon(PhosphorIcons.identificationCard(PhosphorIconsStyle.fill),
                      size: 20, color: context.color.secondary),
                ),
              ),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.verifyYourNinToKeepUsingCleer,
                      style: context.typo.titleSmall.copyWith(color: context.color.background)),
                  const Gap(2),
                  Text(tr.newRuleForEveryAccount, style: context.typo.bodySmall.copyWith(color: context.color.blue200)),
                ]),
              ),
              const Gap(8),
              PhosphorIcon(PhosphorIcons.caretRight(PhosphorIconsStyle.bold), size: 14, color: context.color.blue300),
            ]),
          ),
        ),
      );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.count, this.action, this.onAction});
  final String title;
  final int? count;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(children: [
        Text(title, style: context.typo.titleSmall),
        if (count != null) ...[
          const Gap(8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(color: context.color.successLight, borderRadius: BorderRadius.circular(10)),
            child: Text('$count',
                style: context.typo.labelSmall.copyWith(color: context.color.success, fontSize: 11, fontWeight: FontWeight.w600)),
          ),
        ],
        const Spacer(),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Text(action!, style: context.typo.labelMedium.copyWith(color: context.color.blue700)),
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
          border: Border.all(color: context.color.outline),
        ),
        child: Column(children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) Divider(height: 1, color: context.color.grayComponent),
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
    final other = a.sender?.id == me ? a.recipient : a.sender;
    final release = a.status == AgreementStatus.readyForRelease;
    final head = release
        ? tr.deliveredYour(other?.firstName ?? '', a.description.split(',').first)
        : tr.requestedAmount(other == null ? '' : '${other.firstName} ${other.lastName}'.trim(), naira(a.amount));
    final sub = release ? tr.confirmReceiptToRelease(naira(a.amount)) : tr.fundToStartWork(a.description.split(':').first);
    return InkWell(
      onTap: () => AgreementDetailsRoute(id: a.id!).push(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: context.color.infoLight, borderRadius: BorderRadius.circular(12)),
            child: Center(
              child: PhosphorIcon(release ? PhosphorIcons.package(PhosphorIconsStyle.fill) : PhosphorIcons.moneyWavy(PhosphorIconsStyle.fill),
                  size: 20, color: context.color.secondary),
            ),
          ),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(head, style: context.typo.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              const Gap(2),
              Text(sub, style: context.typo.bodySmall.copyWith(color: context.color.grey600), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const Gap(8),
          Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(15)),
            child: Text(tr.review, style: context.typo.labelSmall.copyWith(color: context.color.white, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }
}
