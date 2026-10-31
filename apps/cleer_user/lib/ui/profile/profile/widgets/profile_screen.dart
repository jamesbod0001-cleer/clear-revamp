import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/storage/file_url_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/action_alerts/widgets/action_alerts_carousel.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/log_out/view_model/log_out_view_model.dart';
import 'package:cleer/ui/auth/log_out/widgets/log_out_button.dart';
import 'package:cleer/ui/core/extensions/error_ui_extensions.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/images/app_image.dart';
import 'package:cleer_ui/widgets/images/blur_hash_widget.dart';
import 'package:cleer_ui/widgets/trust_score_badge.dart';
import 'package:cleer_ui/widgets/tiles/menu_description_tile.dart';
import 'package:cleer_ui/widgets/menu_section_header.dart';
import 'package:cleer/ui/profile/profile/widgets/user_performance_stats_card.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer/ui/profile/close_account/exit_survey_sheet.dart';
import 'package:cleer/ui/wallet/widgets/wallet_screen.dart' show kWalletEnabled;
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cleer_api/cleer_api.dart' show kycRepositoryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:skeletonizer/skeletonizer.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final userState = ref.watch(userProfileProvider);
    final user = userState.value;

    final bool viewModelsLoading = ref.watch(logOutViewModelProvider).isLoading;

    final bool isRedirectingOrSyncing = ref
        .watch(authUseCaseProvider)
        .maybeWhen(
          data: (state) => state is SignedOut,
          loading: () => true,
          orElse: () => false,
        );

    bool isLoading =
        viewModelsLoading || isRedirectingOrSyncing || userState.isLoading;

    final statsState = ref.watch(userPerformanceStatsProvider);
    final stats = statsState.value ?? (0, 0.0, 0.0);
    final currencyFormat = NumberFormat.currency(
      symbol: l10n.nairaSign,
      decimalDigits: 0,
    );

    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    return AppOfflineBannerWrapper(
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: Dimens.padding.p18,
          titleTextStyle: context.typo.headlineSmall,
          title: Container(
            height: Dimens.size.s54,
            alignment: .bottomLeft,
            child: Text(l10n.profile),
          ),
          toolbarHeight: Dimens.size.s70,
        ),
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: Dimens.of(
                  context,
                ).edgeInsetsScreenHorizontal.copyWith(top: Dimens.padding.p10),
                sliver: SliverList(
                  delegate: SliverChildListDelegate(
                    (!userState.hasError)
                        ? [
                            Row(
                              crossAxisAlignment: .start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: .start,
                                    children: [
                                      Text(
                                        '${user?.firstName} ${user?.lastName}',
                                        style: context.typo.headlineSmall
                                            .copyWith(
                                              fontWeight: AppFontWeights.medium,
                                              fontSize: AppFontSizes.s28,
                                              color: context.color.grey600,
                                            ),
                                      ),
                                      TrustScoreBadge(score: 100),
                                      Gap(Dimens.spacing.sp8),
                                      Text(
                                        l10n.memberSince(
                                          DateFormat(
                                            'd MMM, y',
                                          ).format(user!.createdAt!),
                                        ),
                                        style: context.typo.bodySmall.copyWith(
                                          color: context.color.grey600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Gap(Dimens.spacing.sp20),
                                Column(
                                  children: [
                                    Container(
                                      width: Dimens.radius.r80, // radius * 2
                                      height: Dimens.radius.r80,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: context.color.grayComponent,
                                      ),
                                      child: ClipOval(
                                        child: Builder(
                                          builder: (BuildContext context) {
                                            if (user.profilePicture == null) {
                                              return Center(
                                                child: PhosphorIcon(
                                                  PhosphorIcons.user(),
                                                  size: Dimens.size.s32,
                                                  color: context.color.grey400,
                                                ),
                                              );
                                            }
                                            final profileUrlAsync = ref.watch(
                                              fileUrlProvider(
                                                user.profilePicture!.key,
                                              ),
                                            );
                                            return profileUrlAsync.when(
                                              data: (url) => AppImage(
                                                imageUrl: url,
                                                blurHash:
                                                    user
                                                        .profilePicture!
                                                        .blurHash ??
                                                    '',
                                                fit: BoxFit.cover,
                                              ),
                                              loading: () => BlurHashWidget(
                                                hash:
                                                    user
                                                        .profilePicture!
                                                        .blurHash ??
                                                    '',
                                              ),
                                              error: (_, _) => Center(
                                                child: PhosphorIcon(
                                                  PhosphorIcons.imageBroken(),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            Gap(Dimens.spacing.sp28),

                            Skeletonizer(
                              enabled: statsState.isLoading && !statsState.isReloading,
                              child: UserPerformanceStatsCard(
                                successfulAgreements: stats.$1,
                                totalAmountSent: currencyFormat.format(stats.$2),
                                totalAmountReceived: currencyFormat.format(
                                  stats.$3,
                                ),
                              ),
                            ),
                          ]
                        : [
                            userState.error!.toErrorState(
                              ref,
                              variant: .card,
                              onRetry: () =>
                                  ref.invalidate(userProfileProvider),
                            ),
                          ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: ActionAlertsCarousel(topSpacing: Dimens.spacing.sp28),
              ),
              SliverPadding(
                padding: Dimens.mobile.edgeInsetsScreenHorizontal,
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Gap(Dimens.spacing.sp28),
                    const AccountLimitCard(),
                    Gap(Dimens.spacing.sp28),

                    // v5 — identity & limits
                    const MenuSectionHeader(title: 'Verification'),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.identificationCard(.duotone),
                      title: 'Verify ID (NIN)',
                      content: 'Raise your account limit from ₦10,000 to ₦1,000,000',
                      onTap: () => VerifyIdentityRoute().push(context),
                    ),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.buildings(.duotone),
                      title: 'Business (CAC)',
                      content: 'Registered business badge · ₦20,000,000 limit',
                      onTap: () => BusinessVerificationRoute().push(context),
                      showBottomPadding: false,
                    ),
                    Gap(Dimens.spacing.sp40),

                    // v2–v5 — grow
                    const MenuSectionHeader(title: 'Grow with Cleer'),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.storefront(.duotone),
                      title: 'My storefront',
                      content: 'Sell from one link · unlocks after 5 completed deals',
                      onTap: () => StorefrontRoute().push(context),
                    ),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.link(.duotone),
                      title: 'Payment links',
                      content: 'Get paid into escrow from Instagram, WhatsApp or your website',
                      onTap: () => PaymentLinksRoute().push(context),
                    ),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.gift(.duotone),
                      title: 'Refer & earn',
                      content: 'Give ₦500, get ₦1,000',
                      onTap: () => ReferralsRoute().push(context),
                    ),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.medal(.duotone),
                      title: 'Cleer Levels',
                      content: 'Faster releases and cashback as you complete deals',
                      onTap: () => LevelsRoute().push(context),
                    ),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.sealCheck(.duotone),
                      title: 'Seller badge',
                      content: 'Share your verified badge on Instagram & WhatsApp',
                      onTap: () => SellerBadgeRoute().push(context),
                    ),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.wallet(.duotone),
                      title: kWalletEnabled ? 'Cleer Wallet' : 'Cleer Wallet · Coming soon',
                      content: 'Keep released funds in Cleer for instant payments',
                      onTap: () => WalletRoute().push(context),
                      showBottomPadding: false,
                    ),
                    Gap(Dimens.spacing.sp40),

                    MenuSectionHeader(title: l10n.payoutDestination),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.bank(.duotone),
                      title: l10n.payoutAccounts,
                      content:
                          l10n.manageTheBankAccountThatReceivesReleasedFunds,
                      onTap: () => PayoutDestinationRoute().go(context),
                      showBottomPadding: false,
                    ),
                    Gap(Dimens.spacing.sp40),

                    MenuSectionHeader(title: l10n.settings),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.key(.duotone),
                      title: l10n.accountAndSecurity,
                      content:
                          l10n.viewYourAccountDetailsAndChangeYourLoginPassword,
                      onTap: () => AccountSecurityRoute().go(context),
                      showBottomPadding: false,
                    ),
                    // MenuDescriptionTile(
                    //   icon: PhosphorIcons.bell(.duotone),
                    //   title: l10n.manageNotifications,
                    //   content: l10n
                    //       .chooseHowYouReceiveAlertsForReleasesNewDealsAndStatusChanges,
                    //   onTap: () => ManageNotificationsRoute().go(context),
                    //   showBottomPadding: false,
                    // ),
                    Gap(Dimens.spacing.sp40),

                    MenuSectionHeader(title: l10n.legalAndPolicies),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.scroll(.duotone),
                      title: l10n.termsAndPolicies,
                      content: l10n
                          .viewTheRulesAndAgreementsThatGovernYourUseOfTheCleerPlatform,
                      onTap: () => TermsAndPoliciesRoute().go(context),
                    ),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.fileLock(.duotone),
                      title: l10n.dataUsageAndPrivacy,
                      content: l10n
                          .seeHowYourTransactionAndIdentityDataIsUsedToSecureYourDeals,
                      onTap: () => DataPrivacyRoute().go(context),
                      showBottomPadding: false,
                    ),
                    Gap(Dimens.spacing.sp40),

                    MenuSectionHeader(title: l10n.assistanceAndFeedback),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.question(.duotone),
                      title: l10n.helpAndSupport,
                      content: l10n.findAnswersOrReachOurSupportTeam,
                      onTap: () => HelpSupportRoute().go(context),
                    ),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.star(.duotone),
                      title: l10n.rateCleerOnPlayStore,
                      content:
                          l10n.shareYourExperienceAndHelpUsBuildABetterPlatform,
                      onTap: () => launchUrl(Uri.parse('https://play.google.com/store/apps/details?id=com.cleerpayments.cleer'), mode: LaunchMode.externalApplication),
                    ),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.shieldWarning(.duotone),
                      title: 'Verify a Cleer link',
                      content: 'Check a link is genuine before you pay',
                      onTap: () => const VerifyLinkRoute().push(context),
                    ),
                    MenuDescriptionTile(
                      icon: PhosphorIcons.userMinus(.duotone),
                      title: 'Pause or close account',
                      content: 'Take a break or leave Cleer',
                      onTap: () => CustomBottomSheet.show(context: context, child: ExitSurveySheet(
                        onClaimOffer: (reason) => _account(context, ref, 'claimOffer', reason),
                        onPause: () => _account(context, ref, 'pause', null, signOut: true),
                        onCloseAnyway: (reason) => _account(context, ref, 'close', reason, signOut: true),
                      )),
                      showBottomPadding: false,
                    ),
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
                    crossAxisAlignment: .start,
                    mainAxisAlignment: .end,
                    children: [
                      Gap(Dimens.spacing.sp70),
                      LogOutButton(),
                      Gap(Dimens.spacing.sp24),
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


/// v5 — exit survey actions (account-action function). Pause/close sign the user out afterwards.
Future<void> _account(BuildContext context, WidgetRef ref, String action, Object? reason, {bool signOut = false}) async {
  final r = await ref.read(kycRepositoryProvider).accountAction(action, {if (reason != null) 'reason': reason.toString().split('.').last.replaceAllMapped(RegExp(r'[A-Z]'), (m) => '_${m[0]}').toUpperCase()});
  if (!context.mounted) return;
  r.fold((m) async {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m['message']?.toString() ?? 'Done')));
    if (signOut) await ref.read(logOutViewModelProvider.notifier).logOut();
  }, (f) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(f)))));
}
