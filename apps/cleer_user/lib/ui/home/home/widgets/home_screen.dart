import 'package:cleer/ui/storefront/share/phone_numbers.dart';
import 'package:cleer/ui/first_deal/first_deal_screens.dart';
import 'package:cleer/ui/storefront/widgets/product_requests.dart';
import 'package:cleer/domain/providers/activity/activity_provider.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/policies/home_deal_summary.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreements/state/agreements_state.dart';
import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner.dart';
import 'package:cleer/ui/home/home/view_model/notification_permission_view_model.dart';
import 'package:cleer/ui/home/home/widgets/activity_bell_button.dart';
import 'package:cleer/ui/home/home/widgets/escrow_summary_card.dart';
import 'package:cleer/ui/home/home/widgets/home_extras.dart';
import 'package:cleer/ui/home/home/widgets/home_returning.dart';
import 'package:cleer/domain/services/home_privacy.dart';
import 'package:cleer/ui/home/home/widgets/needs_action_copy.dart';
import 'package:cleer/ui/home/home/widgets/notification_permission_bottom_sheet.dart';
import 'package:cleer/ui/home/home/widgets/quick_actions_section.dart';
import 'package:cleer/ui/home/home/widgets/service_notice_banner.dart';
import 'package:cleer/ui/home/home/widgets/setup_checklist_card.dart';
import 'package:cleer/ui/home/home/widgets/trust_score_explainer_sheet.dart';
import 'package:cleer/ui/kyc/widgets/legacy_nin_banner.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/profile/account_security/widgets/new_device_screen.dart';
import 'package:cleer/ui/security/takeover/takeover_screens.dart';
import 'package:cleer/domain/providers/security_lock_provider.dart' show securityLockProvider;
import 'package:cleer/ui/profile/profile/widgets/profile_screen.dart' show AccountOnHoldBanner;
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
import 'package:url_launcher/url_launcher.dart';
import 'package:cleer/ui/guide/guide_screen.dart';
import 'package:cleer/ui/core/format/span.dart';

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
      // Secure-Device: a phone that is new to the account is asked "Is this your phone?" once. Then
      // Edge-ID-Takeover: an account the server has locked opens on the lock page.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!context.mounted) return;
        await askAboutNewDevice(context, ref);
        if (context.mounted) await showLockIfLocked(context, ref);
      });
      return null;
    }, const []);

    final guest = ref.watch(guestModeProvider);
    final user = ref.watch(userProfileProvider).value;
    // "Hide amounts on Home" (Profile → Security → Sharing this phone?): dots until the eye is tapped.
    final hideAmounts = ref.watch(hideAmountsProvider).value ?? false;
    final amountsHidden = hideAmounts && !ref.watch(amountsShownProvider);
    final ongoingState = ref.watch(userOngoingAgreementsProvider);
    final needsAction = ref.watch(needsActionAgreementsProvider);
    final awaiting = ref.watch(awaitingOtherPartyAgreementsProvider);
    void openAgreements(OngoingAgreementFilter filter) {
      ref.read(agreementsViewModelProvider.notifier).openWithFilter(filter);
      AgreementsRoute().go(context);
    }
    // What the user paid and what is held for them as a seller are separate figures: adding them read like a balance.
    final protectedState = ref.watch(homeDealSummaryProvider);
    final summary = protectedState.value ?? const HomeDealSummary();
    final limit = ref.watch(accountLimitProvider).value;
    final activityState = ref.watch(userActivitiesProvider);
    final whatsAppChat = guest ? null : ref.watch(paymentConfigurationProvider).value?['whatsAppChat'] as String?;
    final activities = activityState.value?.items ?? const <Activity>[];
    final eligibility = ref.watch(storefrontEligibilityProvider).value;
    final completed = eligibility?.completedCount ?? 0;
    final isLoading = (ongoingState.isLoading && !ongoingState.isReloading) ||
        (protectedState.isLoading && !protectedState.isReloading);
    final isNewUser = !isLoading && (ongoingState.value?.isEmpty ?? true) && completed == 0 && activities.isEmpty;
    // Prototype v2: "We've missed you" after a quiet spell, and the sellers this person paid before.
    final finished = ref.watch(userCompletedAgreementsProvider).value?.items ?? const <Agreement>[];
    final winBack = !isLoading && ongoingState.hasValue && !ref.watch(winBackDismissedProvider) &&
        winBackDue(isNewUser: isNewUser, open: ongoingState.value ?? const [], finished: finished, now: DateTime.now());
    final tier = limit?.tier;
    final currentLevel = cleerLevelOf(eligibility, tier);
    // No level before the first completed transaction (Bronze needs 1+), so the Home tile stays hidden until then.
    final level = levelSpecs.where((s) => s.level == currentLevel).firstOrNull;
    // Nothing more can move until the account is verified: either it has used its phone-only allowance, or (where ID
    // is required before the first transaction) it never had one. The figure is the server's.
    final legacyGate = !guest && limit != null && limit.mustVerifyId;
    final lock = guest ? null : ref.watch(securityLockProvider).value;
    // The real score, or none while it loads or if it can't be read: never a stand-in number.
    final score = eligibility?.trustScore;
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? tr.goodMorning : hour < 17 ? tr.goodAfternoon : tr.goodEvening;
    // Until the ID check gives the legal name, the account carries a placeholder: greet without it.
    final unnamed = isPlaceholderName(user?.firstName);
    final name = unnamed ? (user == null ? tr.guest : tr.home2Unnamed) : user!.firstName;
    final initials = (unnamed ? <String?>[] : [user?.firstName, user?.lastName])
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
      ref.invalidate(accountLimitProvider);
    }

    final header = _Header(
      greeting: greeting,
      name: name,
      initials: initials.isEmpty ? '·' : initials,
      onProfile: () => ProfileRoute().go(context),
    );
    // What needs the user, the notices, the two actions and the balance card.
    final top = <Widget>[
      // Prototype v2 order: what needs you first, then the two actions, then the balance card.
      // Shops the buyer asked on Find a product, while any request is open.
      const ProductRequestsHomeCard(),
      // Prototype v2: payouts are paused while the account is locked for its owner's protection.
      if (lock?.locked == true) ...[
        AccountOnHoldBanner(onTap: () => TakeoverScreen.open(context, lock!)),
        const Gap(20),
      ],
      if (legacyGate) ...[
        LegacyNinBanner(firstTime: limit.idRequired && limit.used == 0),
        const Gap(20),
      ],
      if (needsAction.isNotEmpty) ...[
        _SectionTitle(
          title: tr.needsYourActionTitle,
          count: needsAction.length,
          action: tr.viewAllLower,
          onAction: () => openAgreements(OngoingAgreementFilter.needsAction),
        ),
        const Gap(12),
        _Card(children: [
          for (final a in needsAction.take(2)) _AlertRow(agreement: a, me: user?.id, hideAmounts: amountsHidden),
        ]),
        const Gap(20),
      ],
      if (winBack) ...[
        HomeWinBackCard(firstName: unnamed ? null : user?.firstName),
        const Gap(20),
      ],
      // What the Cleer team is telling everyone right now (slow banks, late codes, paused couriers).
      const ServiceNoticeBanner(),
      const QuickActionsSection(),
      const Gap(20),
      // The balance card carries the held amount and the two counts only. Deal stages, level and
      // limit are under "More".
      EscrowSummaryCard(
        currentlyProtectedAmount: summary.paidByYou,
        paidDealCount: summary.paidDealCount,
        comingToYouAmount: summary.comingToYou,
        onComingToYouTap: () => openAgreements(OngoingAgreementFilter.receiving),
        amountsHidden: amountsHidden,
        onAmountsToggle: hideAmounts ? () => ref.read(amountsShownProvider.notifier).toggle() : null,
        trustScore: score,
        needsActionCount: needsAction.length,
        awaitingOtherPartyCount: awaiting.length,
        isNewAccount: isNewUser,
        isLoading: isLoading,
        hasError: (ongoingState.hasError && !ongoingState.hasValue) || (protectedState.hasError && !protectedState.hasValue),
        onRetry: refresh,
        onNeedsActionTap: () => openAgreements(OngoingAgreementFilter.needsAction),
        onAwaitingTap: () => openAgreements(OngoingAgreementFilter.awaitingOtherParty),
        onTrustScoreTap: openTrust,
        onWalletTap: () => WalletRoute().push(context),
      ),
      const Gap(12),
      if (user != null && !isNewUser && payAgainCandidates(finished, user.id).isNotEmpty) ...[
        HomePayAgain(finished: finished, me: user),
        const Gap(16),
      ],
      // Only while Cleer answers on WhatsApp (the number comes with the payment settings).
      if (whatsAppChat != null) ...[
        _WhatsAppBanner(number: whatsAppChat),
        const Gap(12),
      ],
    ];
    // The guided first deal for someone new, or recent activity for everyone else.
    final activity = <Widget>[
      if (isNewUser) ...[
        // Someone with no deals yet is offered the guided first deal.
        _LinkRow(
          key: const Key('home-guide'),
          icon: PhosphorIconsBold.compass,
          title: tr.home2Guide,
          subtitle: tr.home2GuideSub,
          onTap: () => openGuides(context),
        ),
        const Gap(12),
        FirstDealCard(firstName: guest || isPlaceholderName(user?.firstName) ? null : user?.firstName),
        const Gap(12),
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
        if (activityState.isLoading && activities.isEmpty) const Center(child: CircularProgressIndicator(color: AppColors.brandDeep))
        else if (activityState.hasError) TextButton(onPressed: () => ref.invalidate(userActivitiesProvider), child: Text(tr.retryActivity))
        else if (activities.isEmpty)
          const _NoActivity()
        else
          _Card(children: [
            for (final a in activities.take(3))
              _ActivityRow(activity: a, onTap: a.id == null ? null : () => ActivityDetailRoute(id: a.id!).push(context)),
          ]),
      ],
    ];
    final help = _LinkRow(
      key: const Key('home-help'),
      icon: PhosphorIconsBold.headset,
      title: tr.home2Help,
      subtitle: tr.home2HelpSub,
      onTap: () => HelpSupportRoute().push(context),
    );
    // Search, the tool links, deals, level and limit: behind "More" on a phone, shown as they are on a wide screen.
    final more = <Widget>[
      const FindProductBar(),
      const Gap(12),
      const HomeToolLinks(),
      const Gap(12),
      const HomeAgents(),
      const Gap(12),
      _Card(children: [
        _MoreTile(icon: PhosphorIconsBold.handshake, title: tr.home2AllDeals, onTap: () => openAgreements(OngoingAgreementFilter.all)),
        if (!isNewUser && level != null)
          _MoreTile(icon: PhosphorIconsBold.medal, title: tr.cleerLevel, value: level.name, onTap: () => LevelsRoute().push(context)),
        if (limit != null && !amountsHidden)
          _MoreTile(
            key: const Key('home-limit-used'),
            icon: PhosphorIconsBold.gauge,
            title: tr.home2Limit,
            value: limit.idRequired ? tr.verifyIdToStart : tr.limitUsedOf(naira(limit.used), naira(limit.limit)),
            // Verifying is what raises a limit, so the row leads there: ID first, then the business check.
            onTap: limit.tier == KycTier.business
                ? null
                : () => limit.tier == KycTier.phone ? VerifyIdentityRoute().push(context) : BusinessVerificationRoute().push(context),
          ),
      ]),
      // For someone who has used Cleer before: the next level, shop orders to repeat, and what is
      // coming up. Each shows only when it has something to say.
      if (!isNewUser && !isLoading) ...[
        const Gap(12),
        HomeLevelProgress(current: currentLevel, completed: completed),
        const HomeBuyAgain(),
        const HomeComingUp(),
      ],
    ];
    final footer = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      const PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 13, color: AppColors.green700),
      const Gap(6),
      Text(tr.homeProtectedByCleer, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: AppColors.grey500)),
      const Gap(6),
      GestureDetector(
        key: const Key('home-how-it-works'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HowItWorksScreen())),
        child: Text(tr.howItWorks,
            style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.brandDeep)),
      ),
    ]);

    // A phone (or a narrow window): one column, as the prototype draws it.
    Widget narrow() => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
              children: [
                header,
                const Gap(20),
                ...top,
                const Gap(8),
                ...activity,
                const Gap(12),
                help,
                const Gap(12),
                _More(children: more),
                const Gap(20),
                footer,
              ],
            ),
          ),
        );

    // Web-Home: what to do now on the left; activity, the "More" tools (open) and help on the right.
    Widget wide() => ListView(
          key: const Key('home-wide'),
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 28),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: homeWideMaxWidth),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      key: const Key('home-wide-left'),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [header, const Gap(20), ...top]),
                    ),
                    const Gap(24),
                    Expanded(
                      key: const Key('home-wide-right'),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        ...activity,
                        const Gap(12),
                        ...more,
                        const Gap(12),
                        help,
                      ]),
                    ),
                  ]),
                  const Gap(20),
                  footer,
                ]),
              ),
            ),
          ],
        );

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
              // The space Home actually gets (the sidebar on tablet and desktop takes its share), not the window.
              child: LayoutBuilder(builder: (context, box) => box.maxWidth >= homeWideMinWidth ? wide() : narrow()),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Content width from which Home lays out in two columns.
const homeWideMinWidth = 900.0;

/// The widest the two-column Home grows.
const homeWideMaxWidth = 1200.0;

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
                backgroundColor: AppColors.primary,
                child: Text(initials,
                    style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.secondary)),
              ),
              const Gap(12),
              Flexible(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(greeting, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.3, color: AppColors.grey600)),
                  const Gap(1),
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typo.bodyMedium.copyWith(
                          fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -.18, height: 1.3, color: AppColors.grey1000)),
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
        Text(title, style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
        if (count != null) ...[
          const Gap(8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(10)),
            child: Text('$count',
                style: context.typo.labelSmall.copyWith(color: AppColors.success, fontSize: 11, fontWeight: FontWeight.w600, height: 1.3)),
          ),
        ],
        const Spacer(),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Text(action!, style: context.typo.bodySmall.copyWith(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.brandDeep)),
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
          border: Border.all(color: AppColors.border),
        ),
        child: Column(children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
            c,
          ],
        ]),
      );
}

class _AlertRow extends StatelessWidget {
  const _AlertRow({required this.agreement, required this.me, this.hideAmounts = false});
  final Agreement agreement;
  final String? me;
  final bool hideAmounts;

  @override
  Widget build(BuildContext context) {
    final a = agreement;
    final (head, sub) = needsActionCopy(a, me, hideAmounts: hideAmounts);
    return InkWell(
      onTap: () => AgreementDetailsRoute(id: a.id!).push(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
            child: Center(child: Assets.images.handshake.image(width: 24)),
          ),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(head,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
              const Gap(2),
              Text(sub,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: AppColors.grey600)),
            ]),
          ),
          const Gap(12),
          Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(15)),
            child: Text(tr.review, style: context.typo.labelSmall.copyWith(color: AppColors.onHero, fontSize: 12, fontWeight: FontWeight.w600, height: 1.3)),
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
      ActivityType.agreement => (AppColors.brandTint, Assets.images.handshake.image(width: 22)),
      ActivityType.payment => (AppColors.successLight, const PhosphorIcon(PhosphorIconsDuotone.moneyWavy, size: 20, color: AppColors.success)),
      ActivityType.delivery => (AppColors.amberTint, const PhosphorIcon(PhosphorIconsDuotone.truck, size: 20, color: AppColors.amberText)),
      ActivityType.dispute => (AppColors.errorLight, const PhosphorIcon(PhosphorIconsDuotone.flag, size: 20, color: AppColors.error)),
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
                  style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w500, height: 1.3, color: AppColors.grey1000)),
              const Gap(2),
              Text(time.isEmpty ? a.heading : '${a.heading} · $time',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: AppColors.grey600)),
            ]),
          ),
          if (a.formattedAmount != null) ...[
            const Gap(12),
            Text(a.formattedAmount!,
                style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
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
          border: Border.all(color: AppColors.border),
        ),
        child: Column(children: [
          const PhosphorIcon(PhosphorIconsDuotone.clockCounterClockwise, size: 24, color: AppColors.brandDeep),
          const Gap(4),
          Text(tr.noActivityYet, style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
          const Gap(4),
          Text(tr.yourFirstTransactionWillShowUpHere,
              textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: AppColors.grey600)),
        ]),
      );
}


/// "Use Cleer in WhatsApp": opens a chat with Cleer's own number.
class _WhatsAppBanner extends StatelessWidget {
  const _WhatsAppBanner({required this.number});
  final String number;

  @override
  Widget build(BuildContext context) => Material(
        key: const Key('home-whatsapp'),
        color: AppColors.successLight,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: AppColors.green200)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => launchUrl(waLink(number, tr.home2WhatsAppHello), mode: LaunchMode.externalApplication),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(12)),
                child: const Center(child: PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: 22, color: AppColors.secondary)),
              ),
              const Gap(12),
              Expanded(
                child: Text(tr.home2WhatsApp,
                    style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
              ),
              const Gap(8),
              const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.success),
            ]),
          ),
        ),
      );
}

/// A white row that leads somewhere: an icon, a title, a line under it and an arrow.
class _LinkRow extends StatelessWidget {
  const _LinkRow({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap, this.trailing});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Material(
        color: context.color.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: AppColors.border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              PhosphorIcon(icon, size: 22, color: AppColors.secondary),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
                  const Gap(2),
                  Text(subtitle, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: AppColors.grey600)),
                ]),
              ),
              const Gap(8),
              trailing ?? const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.secondary),
            ]),
          ),
        ),
      );
}

/// "More": closed until tapped, so Home opens on what to do next. Search, the tool links, deals, level and limit.
class _More extends StatefulWidget {
  const _More({required this.children});
  final List<Widget> children;

  @override
  State<_More> createState() => _MoreState();
}

class _MoreState extends State<_More> {
  bool open = false;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _LinkRow(
          key: const Key('home-more'),
          icon: PhosphorIconsBold.squaresFour,
          title: tr.home2More,
          subtitle: tr.home2MoreSub,
          onTap: () => setState(() => open = !open),
          trailing: PhosphorIcon(open ? PhosphorIconsBold.caretUp : PhosphorIconsBold.caretDown, size: 14, color: AppColors.secondary),
        ),
        if (open) ...[const Gap(12), ...widget.children],
      ]);
}

/// One line under "More": what it is, its current value when there is one, and an arrow when it leads somewhere.
class _MoreTile extends StatelessWidget {
  const _MoreTile({super.key, required this.icon, required this.title, this.value, this.onTap});
  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            PhosphorIcon(icon, size: 18, color: AppColors.secondary),
            const Gap(12),
            Expanded(child: Text(title, style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w500, height: 1.3, color: AppColors.grey1000))),
            if (value != null) ...[
              const Gap(8),
              Flexible(
                child: Text(value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: AppColors.grey600)),
              ),
            ],
            if (onTap != null) ...[const Gap(8), const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: AppColors.grey600)],
          ]),
        ),
      );
}
