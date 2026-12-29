import 'package:cleer/ui/security/blocked/blocked_people.dart';
import 'package:cleer/ui/profile/saved_cards/saved_cards_screen.dart';
import 'package:cleer/ui/whatsapp/connect_whatsapp_screen.dart' show WhatsAppScreen;
import 'package:cleer/ui/whatsapp/sell/sell_on_whatsapp.dart' show SellOnWhatsAppScreen;
import 'package:cleer/ui/profile/language_settings_screen.dart';
import 'package:cleer/ui/trust/trust_band_ui.dart';
import 'dart:async';

import 'package:cleer/ui/trust/trust_more_screens.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/log_out/view_model/log_out_view_model.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer/domain/providers/trust/trust_history_provider.dart';
import 'package:cleer/ui/home/home/widgets/trust_score_explainer_sheet.dart';
import 'package:cleer/ui/kyc/widgets/legacy_nin_banner.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer/ui/profile/close_account/exit_survey_sheet.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer/ui/business/tools/real_tools.dart' show realRules, realRuleProvider;
import 'package:intl/intl.dart';
import 'package:cleer/ui/profile/profile/widgets/sell_free_card.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/domain/providers/security_lock_provider.dart' show securityLockProvider;
import 'package:cleer/domain/providers/security_settings_provider.dart';
import 'package:cleer/domain/use_cases/push/push_notification_use_case.dart' show pushNotificationUseCaseProvider;
import 'package:cleer/ui/home/home/widgets/home_returning.dart' show agoText;
import 'package:cleer/ui/home/home/widgets/notification_permission_bottom_sheet.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/add_bank_account_bottom_sheet.dart';
import 'package:cleer/ui/security/takeover/takeover_screens.dart' show TakeoverScreen;

/// Profile, laid out like the prototype: identity card with trust ring and
/// badges, stats, payout account, then grouped settings.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final userState = ref.watch(userProfileProvider);
    final user = userState.value;
    // A guest is a new preview account, as in the prototype: no deals of their own, no trust score yet, and a sample
    // payout bank. The sample deals on Home and Transactions are there to look at, not counted as theirs.
    final stats = guest
        ? (0, 0.0, 0.0)
        : ref.watch(userPerformanceStatsProvider).value ?? (0, 0.0, 0.0);
    final eligibility = ref.watch(storefrontEligibilityProvider).value;
    final tier = ref.watch(accountLimitProvider).value?.tier;
    final idVerified = tier != null && tier != KycTier.phone;
    final banks =
        ref.watch(userPayoutDestinationsProvider).value ??
        const <PayoutDestination>[];
    final bank = guest ? SampleData.payoutBank : latestPayoutDestination(banks);
    final bioOn = ref.watch(biometricEnabledProvider).value ?? false;
    final emailOk = user?.isEmailVerified == true;
    final phoneOk =
        ref
            .watch(authUseCaseProvider)
            .value
            ?.currentUserAuthIdentity
            ?.isPhoneVerified ==
        true;
    final isNew =
        stats.$1 == 0 &&
        (ref.watch(userOngoingAgreementsProvider).value?.isEmpty ?? true);
    final idRequired = ref.watch(accountLimitProvider).value?.idRequired ?? false;
    final legacyGate = !guest && tier == KycTier.phone && (!isNew || idRequired);
    final score = guest ? null : eligibility?.trustScore;
    final myHistory = guest ? null : ref.watch(trustHistoryProvider).value;
    final myRating = myHistory?.rating;
    final myRatings = myHistory?.ratings ?? 0;
    final referral = guest ? null : ref.watch(referralSummaryProvider).value;
    final completedDeals = eligibility?.completedCount ?? stats.$1;
    final currentLevel = cleerLevelFor(
      completed: completedDeals,
      lostDisputes: eligibility?.lostDisputes ?? 0,
      tier: tier ?? (eligibility?.ninVerified == true ? KycTier.nin : KycTier.phone),
    );
    // The same level the server holds, Levels and Home show: none until the first completed transaction, then Bronze.
    final specs = levelSpecs;
    final levelIndex = specs.indexWhere((l) => l.level == currentLevel);
    final levelNow = levelIndex < 0 ? null : specs[levelIndex];
    final levelNext = levelIndex + 1 < specs.length ? specs[levelIndex + 1] : null;
    final c = context.color;
    final lock = guest ? null : ref.watch(securityLockProvider).value;
    final security = guest ? SecuritySettings.none : ref.watch(securitySettingsProvider).value ?? SecuritySettings.none;

    if (userState.isLoading || ref.watch(logOutViewModelProvider).isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.brandDeep));
    }

    final name = guest
        ? tr.guest
        : '${user?.firstName ?? ''} ${user?.lastName ?? ''}'.trim();
    final initials = name
        .split(' ')
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    final since = guest
        ? tr.sampleDataLabel
        : user?.createdAt == null
        ? tr.joinedToday
        : tr.memberSinceDate(DateFormat('MMMM y').format(user!.createdAt!));
    final phone = guest ? tr.previewAccount : _fmtPhone(user?.phoneNumber);

    void openTrust() => TrustScoreExplainerSheet.show(
      context,
      factors: TrustScoreFactors(
        score: score ?? 0,
        completedAgreements: stats.$1,
        onTimeReleaseRate: stats.$1 == 0
            ? 1
            : 1 - (eligibility?.lostDisputes ?? 0) / stats.$1,
        disputesLost: eligibility?.lostDisputes ?? 0,
        isPhoneVerified: phoneOk,
        isEmailVerified: emailOk,
      ),
    );
    void verifyEmail() => guestGuard(
      context,
      ref,
      () => (user?.email == null ? AddEmailRoute() : VerifyEmailRoute()).push(
        context,
      ),
    );

    final badges = <(PhosphorIconData, String, _BadgeTone, VoidCallback?)>[
      if (guest)
        (
          PhosphorIconsBold.eye,
          tr.previewMode,
          _BadgeTone.neutral,
          null,
        )
      else if (phoneOk)
        (
          PhosphorIconsFill.checkCircle,
          tr.phoneVerified,
          _BadgeTone.ok,
          null,
        )
      else
        (
          PhosphorIconsBold.warningCircle,
          tr.phoneNotVerified,
          _BadgeTone.warn,
          null,
        ),
      if (emailOk)
        (
          PhosphorIconsFill.checkCircle,
          tr.emailVerified,
          _BadgeTone.ok,
          null,
        )
      else
        (
          PhosphorIconsBold.warningCircle,
          tr.emailNotVerified,
          _BadgeTone.warn,
          verifyEmail,
        ),
      if (idVerified)
        (
          PhosphorIconsFill.sealCheck,
          tr.idVerifiedLabel,
          _BadgeTone.ok,
          null,
        )
      else
        (
          PhosphorIconsBold.identificationCard,
          tr.verifyIdLabel,
          _BadgeTone.info,
          () => guestGuard(
            context,
            ref,
            () => VerifyIdentityRoute().push(context),
          ),
        ),
      (
        PhosphorIconsFill.bank,
        bank == null ? tr.noPayoutBank : tr.bankLinked,
        _BadgeTone.neutral,
        // Prototype v2: the badge opens the bank sheet.
        () => guestGuard(context, ref, () => AddBankAccountBottomSheet.show(context)),
      ),
    ];

    final groups = <(String, List<_Item>)>[
      (
        tr.growWithCleer,
        [
          _Item(
            PhosphorIconsDuotone.gift,
            tr.referEarn,
            referral == null || referral.referrals.isEmpty ? tr.profileReferSub : tr.profileReferEarned(naira(referral.earned), referral.referrals.length),
            c.successLight,
            c.success,
            () =>
                guestGuard(context, ref, () => ReferralsRoute().push(context)),
          ),
          _Item(
            PhosphorIconsDuotone.medal,
            tr.cleerLevels,
            levelNow == null ? tr.profileNoLevelYet : levelNext == null ? levelNow.name : completedDeals >= levelNext.threshold ? '${levelNow.name} · ${levelNext.requirement}' : tr.profileLevelProgress(levelNow.name, levelNext.threshold - completedDeals, levelNext.name),
            AppColors.amberTint,
            c.warning,
            () => LevelsRoute().push(context),
          ),
          _Item(
            PhosphorIconsDuotone.wallet,
            tr.cleerWallet,
            tr.comingSoon,
            AppColors.brandTint,
            c.secondary,
            () => WalletRoute().push(context),
          ),
          _Item(
            PhosphorIconsDuotone.whatsappLogo,
            tr.profStartWhatsApp,
            tr.profStartWhatsAppSub,
            c.successLight,
            c.success,
            () => guestGuard(
              context,
              ref,
              () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WhatsAppScreen())),
            ),
          ),
        ],
      ),
      (
        tr.securitySection,
        [
          _Item(
            PhosphorIconsDuotone.fingerprint,
            tr.biometricUnlock,
            bioOn ? tr.onForThisPhone : tr.offLabel,
            c.successLight,
            c.success,
            null,
            toggle: bioOn,
            onToggle: (v) => _setBiometrics(context, ref, v),
          ),
          _Item(
            PhosphorIconsDuotone.identificationCard,
            tr.verifyIdLabel,
            tier == KycTier.business
                ? tr.personalAndBusinessVerified
                : idVerified
                ? tr.personalVerifiedAddBusiness
                : tr.personalIdBusinessCac,
            idVerified ? c.successLight : AppColors.amberTint,
            idVerified ? c.success : c.warning,
            () => guestGuard(
              context,
              ref,
              () => VerifyIdentityRoute().push(context),
            ),
          ),
          _Item(
            PhosphorIconsDuotone.shieldWarning,
            tr.profileVerifyALink,
            tr.checkAnyLinkBeforeYouPay,
            c.errorLight,
            c.error,
            () => const VerifyLinkRoute().push(context),
          ),
          // Prototype v2: codes Cleer texts also go to the verified email, for when the Nigerian number is out of reach.
          _Item(
            PhosphorIconsDuotone.airplaneTilt,
            tr.pfxAbroadCodes,
            security.abroadCodes && security.email != null ? tr.pfxAbroadCodesOn(security.email!) : tr.pfxAbroadCodesOff,
            AppColors.brandTint,
            c.secondary,
            null,
            toggle: security.abroadCodes,
            onToggle: (v) => guestGuard(context, ref, () => _setAbroadCodes(context, ref, v, emailOk: emailOk, hasEmail: user?.email != null)),
            key: const ValueKey('profile-abroad-codes'),
          ),
          _Item(
            PhosphorIconsDuotone.password,
            tr.changePasswordLabel,
            security.passwordChangedAt == null ? '' : tr.pfxLastChanged(agoText(security.passwordChangedAt!, DateTime.now())),
            AppColors.brandTint,
            c.secondary,
            () => guestGuard(
              context,
              ref,
              () => ChangePasswordRoute().push(context),
            ),
          ),
          // Saved cards: the cards the buyer kept to pay faster, and removing one.
          _Item(
            PhosphorIconsDuotone.creditCard,
            tr.savedCardsTitle,
            tr.savedCardsProfileSub,
            AppColors.brandTint,
            c.secondary,
            () => guestGuard(
              context,
              ref,
              () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SavedCardsScreen())),
            ),
          ),
          _Item(
            PhosphorIconsDuotone.deviceMobile,
            tr.signedInDevices,
            guest ? tr.signUpToManageDevices : tr.manageYourDevices,
            AppColors.brandTint,
            c.secondary,
            () => guestGuard(
              context,
              ref,
              () => const SignedInDevicesRoute().push(context),
            ),
          ),
        ],
      ),
      (
        tr.profileTrustSafety,
        [
          _Item(PhosphorIconsDuotone.bank, tr.trustWhereMoneyIs, tr.profileMoneySub, c.successLight, c.success, () => const WhereMoneyIsRoute().push(context)),
          _Item(PhosphorIconsDuotone.shieldCheck, tr.trustGuarantee, tr.profileGuaranteeSub, c.successLight, c.success, () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GuaranteeScreen()))),
          _Item(PhosphorIconsDuotone.chartBar, tr.trustNumbers, tr.profileNumbersSub, AppColors.brandTint, c.secondary, () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CleerNumbersScreen()))),
          _Item(PhosphorIconsDuotone.receipt, tr.trustFeesDeadlines, tr.profileFeesSub, AppColors.brandTint, c.secondary, () => const FeesDeadlinesRoute().push(context)),
          _Item(PhosphorIconsDuotone.shieldWarning, tr.scamShieldTitle, tr.profileScamShieldSub, c.errorLight, c.error, () => const ScamShieldRoute().push(context)),
          _Item(PhosphorIconsDuotone.shieldStar, tr.trustBigDeal, tr.profileBigDealSub, AppColors.brandTint, c.secondary, () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BigDealScreen()))),
          _Item(PhosphorIconsDuotone.prohibit, tr.blockedTitle, tr.profileBlockedSub, c.grayComponent, c.grey800, () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BlockedPeopleScreen()))),
          _Item(PhosphorIconsDuotone.megaphone, tr.trustMakeComplaint, tr.profileComplaintSub, c.grayComponent, c.grey800, () => const ComplaintRoute().push(context)),
        ],
      ),
      (
        tr.preferencesSection,
        [
          _Item(
            PhosphorIconsDuotone.translate,
            tr.languageLabel,
            appLanguages.firstWhere((l) => l.$1 == ref.watch(appLanguageProvider)?.languageCode, orElse: () => ('', tr.languagePhone)).$2,
            AppColors.brandTint,
            c.secondary,
            () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LanguageSettingsScreen())),
          ),
          _Item(
            PhosphorIconsDuotone.bellRinging,
            tr.notificationsLabel,
            tr.pushSmsAndEmail,
            AppColors.amberTint,
            c.warning,
            () => guestGuard(
              context,
              ref,
              () => _openNotifications(context, ref),
            ),
          ),
          _Item(
            PhosphorIconsDuotone.receipt,
            tr.statementsReceipts,
            '',
            c.grayComponent,
            c.grey800,
            () =>
                guestGuard(context, ref, () => StatementsRoute().push(context)),
          ),
          _Item(
            PhosphorIconsDuotone.lockKey,
            tr.dataPrivacyLabel,
            '',
            c.grayComponent,
            c.grey800,
            () => guestGuard(
              context,
              ref,
              () => DataPrivacyRoute().push(context),
            ),
          ),
        ],
      ),
      (
        tr.supportSection,
        [
          _Item(
            PhosphorIconsDuotone.chatsCircle,
            tr.helpSupportLabel,
            tr.chatWithAvaOrOurTeam,
            AppColors.brandTint,
            c.secondary,
            () => HelpSupportRoute().push(context),
          ),
          _Item(
            PhosphorIconsDuotone.scroll,
            tr.termsPoliciesLabel,
            '',
            c.grayComponent,
            c.grey800,
            () => TermsAndPoliciesRoute().push(context),
          ),
          _Item(
            PhosphorIconsDuotone.userMinus,
            tr.closeAccount,
            '',
            c.errorLight,
            c.error,
            () {
              if (guest) return;
              showCloseAccountSheet(context, ref);
            },
          ),
        ],
      ),
    ];

    return AppOfflineBannerWrapper(
      child: Scaffold(
        backgroundColor: AppColors.surfaceMuted,
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  // Prototype v2: "Profile" with My storefront beside it. Business tools sits under Selling, below.
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr.profile,
                          style: context.typo.headlineSmall,
                        ),
                      ),
                      _Pill(
                        key: const ValueKey('profile-my-storefront'),
                        label: tr.myStorefront,
                        icon: PhosphorIconsBold.storefront,
                        onTap: () => StorefrontRoute().push(context),
                      ),
                    ],
                  ),
                  const Gap(14),
                  if (legacyGate) ...[LegacyNinBanner(firstTime: isNew && idRequired), const Gap(16)],
                  if (lock?.locked == true) ...[AccountOnHoldBanner(onTap: () => TakeoverScreen.open(context, lock!)), const Gap(16)],
                  Container(
                    decoration: HeroCard.decoration(radius: 20),
                    clipBehavior: Clip.antiAlias,
                    child: Material(
                    type: MaterialType.transparency,
                    child: OnMint(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // The name, phone and photo card opens Personal details (name, phone, email, photo, password).
                        InkWell(
                          key: const ValueKey('profile-personal-details'),
                          onTap: () => guestGuard(context, ref, () => AccountSecurityRoute().push(context)),
                          child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Row(
                            children: [
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  CircleAvatar(
                                    radius: 34,
                                    backgroundColor: c.white,
                                    child: Text(
                                      initials.isEmpty ? '·' : initials,
                                      style: context.typo.headlineSmall
                                          .copyWith(color: c.secondary),
                                    ),
                                  ),
                                  if (idVerified)
                                    Positioned(
                                      right: -2,
                                      bottom: -2,
                                      child: Container(
                                        width: 24,
                                        height: 24,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: c.secondary,
                                          border: Border.all(
                                            color: c.white,
                                            width: 3,
                                          ),
                                        ),
                                        child: Center(
                                          child: PhosphorIcon(
                                            PhosphorIconsBold.check,
                                            size: 11,
                                            color: c.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const Gap(14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: context.typo.titleLarge.copyWith(
                                        color: AppColors.onHero,
                                      ),
                                    ),
                                    if (idVerified) ...[
                                      const Gap(4),
                                      GestureDetector(
                                        key: const ValueKey('profile-legal-name'),
                                        onTap: () => showLegalNameSheet(context, ref, name),
                                        child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.amberTint,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            PhosphorIcon(
                                              PhosphorIconsFill.lockKey,
                                              size: 10,
                                              color: AppColors.amberText,
                                            ),
                                            const Gap(4),
                                            Text(
                                              tr.legalNameFromNin,
                                              style: context.typo.labelSmall
                                                  .copyWith(
                                                    fontSize: 10,
                                                    color: AppColors.amberText,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      ),
                                    ],
                                    const Gap(4),
                                    Text(
                                      phone,
                                      style: context.typo.bodySmall.copyWith(
                                        color: AppColors.onHeroSoft,
                                      ),
                                    ),
                                    Text(
                                      since,
                                      style: context.typo.bodySmall.copyWith(
                                        color: AppColors.onHeroSoft,
                                      ),
                                    ),
                                    // Your star rating from the people you traded with, as on a ride app.
                                    if (!guest)
                                      Text(
                                        myRating == null || myRatings == 0 ? tr.profileRatingNone : tr.profileRatingLine(myRating.toStringAsFixed(1), myRatings),
                                        key: const ValueKey('profile-rating'),
                                        style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft),
                                      ),
                                  ],
                                ),
                              ),
                              const Gap(10),
                              _TrustRing(score: score, onTap: openTrust),
                            ],
                          ),
                        ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final b in badges)
                                _Badge(
                                  icon: b.$1,
                                  label: b.$2,
                                  tone: b.$3,
                                  onTap: b.$4,
                                ),
                            ],
                          ),
                        ),
                      ],
                    )),
                    ),
                  ),
                  const Gap(16),
                  _Card(
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          children: [
                            _Stat(
                              value: '${stats.$1}',
                              label: tr.completedStat,
                            ),
                            VerticalDivider(width: 1, color: c.grayComponent),
                            _Stat(value: _short(stats.$2), label: tr.totalSent),
                            VerticalDivider(width: 1, color: c.grayComponent),
                            _Stat(
                              value: _short(stats.$3),
                              label: tr.totalReceived,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (!emailOk && !guest) ...[
                    const Gap(16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.brandTint,
                        border: Border.all(color: AppColors.brandLine),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: c.white,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Center(
                              child: PhosphorIcon(
                                PhosphorIconsDuotone.envelopeSimple,
                                size: 20,
                                color: c.secondary,
                              ),
                            ),
                          ),
                          const Gap(12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr.verifyYourEmail,
                                  style: context.typo.titleSmall.copyWith(
                                    color: c.secondary,
                                  ),
                                ),
                                Text(
                                  tr.getReceiptsAndAdd5,
                                  style: context.typo.bodySmall.copyWith(
                                    color: AppColors.brandDeep,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Gap(8),
                          _Pill(
                            label: tr.verifyAction,
                            dark: true,
                            onTap: verifyEmail,
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Gap(22),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr.payoutAccount,
                          style: context.typo.titleSmall,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => guestGuard(
                          context,
                          ref,
                          () => PayoutDestinationRoute().push(context),
                        ),
                        child: Text(
                          tr.manage,
                          style: context.typo.labelMedium.copyWith(
                            color: AppColors.brandDeep,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Gap(12),
                  if (bank == null)
                    InkWell(
                      onTap: () => guestGuard(
                        context,
                        ref,
                        () => PayoutDestinationRoute().push(context),
                      ),
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: c.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppColors.brandLine, width: 1.5),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.brandTint,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: PhosphorIcon(
                                  PhosphorIconsBold.plus,
                                  size: 20,
                                  color: c.secondary,
                                ),
                              ),
                            ),
                            const Gap(12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr.addAPayoutBank,
                                    style: context.typo.titleSmall,
                                  ),
                                  Text(
                                    tr.neededBeforeAnyoneCanPayYou,
                                    style: context.typo.bodySmall.copyWith(
                                      color: c.grey600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            PhosphorIcon(
                              PhosphorIconsBold.caretRight,
                              size: 14,
                              color: c.grey500,
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    _Card(
                      children: [
                        InkWell(
                          onTap: () => guestGuard(
                            context,
                            ref,
                            () => PayoutDestinationRoute().push(context),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: AppColors.bankOrange,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    _bankInitials(bank.bankName),
                                    style: context.typo.labelMedium.copyWith(
                                      color: c.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const Gap(12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${bank.bankName} ••••${_last4(bank.accountNumber)}',
                                        style: context.typo.titleSmall,
                                      ),
                                      Text(
                                        guest
                                            ? tr.previewSuffix(
                                                bank.accountName.toUpperCase(),
                                              )
                                            : tr.nameVerifiedSuffix(
                                                bank.accountName.toUpperCase(),
                                              ),
                                        style: context.typo.bodySmall.copyWith(
                                          color: c.grey600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.successLight,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    guest ? tr.sampleTag : tr.defaultTag,
                                    style: context.typo.labelSmall.copyWith(
                                      color: c.success,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  const Gap(22),
                  Text(tr.profSelling, style: context.typo.titleSmall),
                  const Gap(12),
                  _Selling(guest: guest),
                  // Prototype v2: each group folded, with how many items it holds.
                  for (final (i, g) in groups.indexed) ...[
                    const Gap(12),
                    _FoldGroup(key: ValueKey('profile-group-$i'), title: g.$1, items: g.$2),
                  ],
                  const Gap(22),
                  SizedBox(
                    height: 50,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: c.white,
                        foregroundColor: c.error,
                        side: const BorderSide(color: AppColors.redBorder),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () async {
                        if (guest) {
                          ref.read(guestModeProvider.notifier).exit();
                          const OnboardingRoute().go(context);
                          return;
                        }
                        await ref
                            .read(logOutViewModelProvider.notifier)
                            .logOut();
                      },
                      icon: PhosphorIcon(
                        PhosphorIconsBold.signOut,
                        size: 18,
                      ),
                      label: Text(guest ? tr.exitPreview : tr.logOut),
                    ),
                  ),
                  const Gap(12),
                  Center(
                    child: Text(
                      tr.madeInLagos,
                      style: context.typo.bodySmall.copyWith(color: c.grey500),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _setBiometrics(BuildContext context, WidgetRef ref, bool v) async {
  final svc = ref.read(biometricServiceProvider);
  if (v && !await svc.isAvailable()) {
    if (context.mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr.biometricsArenTSetUpOn)));
    return;
  }
  if (v && !await svc.unlock(reason: tr.confirmToTurnOnBiometricUnlock)) return;
  await svc.setEnabled(v);
  ref.invalidate(biometricEnabledProvider);
}

/// "Codes when abroad": on needs a verified email, so without one the person is taken to add or verify it.
Future<void> _setAbroadCodes(BuildContext context, WidgetRef ref, bool v, {required bool emailOk, required bool hasEmail}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (v && !emailOk) {
    messenger?.showSnackBar(SnackBar(content: Text(tr.pfxAbroadCodesNeedEmail)));
    await (hasEmail ? VerifyEmailRoute() : AddEmailRoute()).push(context);
    return;
  }
  try {
    await ref.read(securitySettingsActionsProvider).setAbroadCodes(v);
    final email = ref.read(userProfileProvider).value?.email ?? '';
    messenger?.showSnackBar(SnackBar(content: Text(v ? tr.pfxAbroadCodesTurnedOn(email) : tr.pfxAbroadCodesTurnedOff)));
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(failureText(e))));
  }
}

/// Profile → Notifications: the first time, the phone's own "allow notifications" ask comes first (prototype v2),
/// unless they are already allowed or push isn't set up here.
Future<void> _openNotifications(BuildContext context, WidgetRef ref) async {
  final push = ref.read(pushNotificationUseCaseProvider.notifier);
  if (await push.shouldAskFromProfile()) {
    await push.markAskedFromProfile();
    if (context.mounted) await NotificationPermissionBottomSheet.show(context);
  }
  if (context.mounted) await ManageNotificationsRoute().push(context);
}

/// Prototype v2 · "Your legal name": why it can't be edited, and a real request to re-check it with NIMC.
Future<void> showLegalNameSheet(BuildContext context, WidgetRef ref, String name) => CustomBottomSheet.show(
      context: context,
      child: _LegalNameSheet(name: name),
    );

class _LegalNameSheet extends HookConsumerWidget {
  const _LegalNameSheet({required this.name});
  final String name;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sent = useState(false);
    final busy = useState(false);
    final c = context.color;
    Future<void> request() async {
      if (sent.value) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr.pfxNameRefreshAlready)));
        return;
      }
      busy.value = true;
      final messenger = ScaffoldMessenger.maybeOf(context);
      try {
        final already = await ref.read(securitySettingsActionsProvider).requestNameRefresh();
        sent.value = true;
        messenger?.showSnackBar(SnackBar(content: Text(already ? tr.pfxNameRefreshAlready : tr.pfxNameRefreshDone)));
      } catch (e) {
        messenger?.showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Column(
      key: const ValueKey('legal-name-sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(12)),
            child: Center(child: PhosphorIcon(PhosphorIconsFill.lockKey, size: 18, color: AppColors.amberText)),
          ),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.pfxLegalNameTitle, style: context.typo.titleMedium),
              Text(tr.pfxLegalNameFrom(name.toUpperCase()), style: context.typo.bodySmall.copyWith(color: c.grey600)),
            ]),
          ),
        ]),
        const Gap(14),
        Text(tr.pfxLegalNameBody, style: context.typo.bodyMedium.copyWith(color: c.grey800, height: 1.5)),
        const Gap(18),
        OutlinedButton(
          key: const ValueKey('legal-name-refresh'),
          onPressed: busy.value ? null : request,
          child: Text(sent.value ? tr.pfxNameRefreshSent : tr.pfxNameRefresh, textAlign: TextAlign.center),
        ),
        const Gap(8),
        TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(tr.close)),
      ],
    );
  }
}

/// Prototype v2 · Profile and Home: the account is locked to protect it (a payout bank change from a new phone), so
/// payouts are paused. Shown only while the server says the account is locked (securityLockProvider).
class AccountOnHoldBanner extends StatelessWidget {
  const AccountOnHoldBanner({super.key, required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.color;
    return Material(
      key: const ValueKey('account-on-hold'),
      color: c.errorLight,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.redBorder)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: c.white, borderRadius: BorderRadius.circular(12)),
              child: Center(child: PhosphorIcon(PhosphorIconsFill.lockKey, size: 18, color: c.error)),
            ),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.pfxHoldTitle, style: context.typo.titleSmall.copyWith(color: c.error)),
                const Gap(2),
                Text(tr.pfxHoldBody, style: context.typo.bodySmall.copyWith(color: c.grey800, height: 1.4)),
              ]),
            ),
            PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: c.error),
          ]),
        ),
      ),
    );
  }
}

String _fmtPhone(String? e164) {
  if (e164 == null) return '';
  final d = e164.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('234') && d.length == 13)
    return '+234 ${d.substring(3, 6)} ${d.substring(6, 9)} ${d.substring(9)}';
  return e164;
}

String _short(double v) {
  if (v >= 1000000) return '₦${(v / 1000000).toStringAsFixed(1)}m';
  if (v >= 1000) return '₦${(v / 1000).round()}k';
  return naira(v);
}

String _last4(String n) => n.length > 4 ? n.substring(n.length - 4) : n;
String _bankInitials(String n) => n
    .split(' ')
    .where((w) => w.isNotEmpty)
    .take(2)
    .map((w) => w[0].toUpperCase())
    .join();

enum _BadgeTone { ok, warn, info, neutral }

class _Badge extends StatelessWidget {
  const _Badge({
    required this.icon,
    required this.label,
    required this.tone,
    this.onTap,
  });
  final PhosphorIconData icon;
  final String label;
  final _BadgeTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.color;
    final (bg, fg) = switch (tone) {
      _BadgeTone.ok => (AppColors.white, c.success),
      _BadgeTone.warn => (AppColors.white, AppColors.warning),
      _BadgeTone.info => (AppColors.onHeroTile, AppColors.onHero),
      _BadgeTone.neutral => (AppColors.onHeroTile, AppColors.onHero),
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.onHeroTile),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PhosphorIcon(icon, size: 12, color: fg),
            const Gap(5),
            Text(
              label,
              style: context.typo.bodySmall.copyWith(
                color: fg,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrustRing extends StatelessWidget {
  const _TrustRing({required this.score, required this.onTap});
  final int? score;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    customBorder: const CircleBorder(),
    child: SizedBox(
      width: 68,
      height: 68,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CircularProgressIndicator(
            value: (score ?? 8) / 100,
            strokeWidth: 6,
            // The ring takes the band's tint on the blue card; the band's word is under the number.
            color: score == null ? AppColors.onHero : trustBandLook(TrustBands.of(score)).tint,
            backgroundColor: AppColors.onHeroFaint,
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  score == null ? tr.newLabel : '$score',
                  style: context.typo.titleMedium.copyWith(
                    color: AppColors.onHero,
                  ),
                ),
                Text(
                  score == null ? tr.trustLabel : trustBandLook(TrustBands.of(score)).label.toUpperCase(),
                  style: context.typo.labelSmall.copyWith(
                    fontSize: 9,
                    color: AppColors.onHeroSoft,
                    letterSpacing: .5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value, label;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: context.typo.titleMedium),
          const Gap(3),
          Text(
            label,
            style: context.typo.bodySmall.copyWith(
              color: context.color.grey600,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.label,
    this.dark = false,
    this.icon,
    required this.onTap,
  });
  final String label;
  final bool dark;
  final PhosphorIconData? icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.color;
    return Material(
      color: dark ? c.primary : c.white,
      shape: StadiumBorder(
        side: BorderSide(color: dark ? c.primary : c.outline),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                PhosphorIcon(icon!, size: 16, color: dark ? c.secondary : AppColors.brandDeep),
                const Gap(6),
              ],
              Text(
                label,
                style: context.typo.labelMedium.copyWith(
                  color: dark ? c.secondary : AppColors.brandDeep,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Profile → Selling (prototype v2): sell on WhatsApp, and Business tools with its Autopilot switch.
/// The switch turns every Autopilot rule on or off together; the rules one by one are on the Autopilot screen.
class _Selling extends HookConsumerWidget {
  const _Selling({required this.guest});
  final bool guest;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.color;
    final rules = guest ? const <(String, String, String, String)>[] : realRules();
    final states = [for (final r in rules) ref.watch(realRuleProvider(r.$1))];
    final on = guest || states.any((s) => s.value == true);
    final saving = useState(false);
    Future<void> setAll(bool v) async {
      if (guest) {
        guestGuard(context, ref, () {});
        return;
      }
      saving.value = true;
      final messenger = ScaffoldMessenger.maybeOf(context);
      try {
        for (final (i, r) in rules.indexed) {
          if (states[i].value != v) await runGrowth(ref.read(growthRepositoryProvider), r.$2, {'enabled': v});
        }
        messenger?.showSnackBar(SnackBar(content: Text(v ? tr.profAutopilotOn : tr.profAutopilotOff)));
      } catch (_) {
        messenger?.showSnackBar(SnackBar(content: Text(tr.profAutopilotFailed)));
      } finally {
        if (context.mounted) {
          for (final r in rules) {
            ref.invalidate(realRuleProvider(r.$1));
          }
          saving.value = false;
        }
      }
    }

    Widget card({required Key key, required Color bg, required Color line, required Widget icon, required Widget title, required String sub, required Widget end, required VoidCallback onTap}) => Material(
      key: key,
      color: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            icon,
            const Gap(12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              title,
              const Gap(2),
              Text(sub, style: context.typo.bodySmall.copyWith(color: c.grey600, height: 1.35)),
            ])),
            const Gap(8),
            end,
          ]),
        ),
      ),
    );
    Widget square(Color bg, PhosphorIconData i, Color fg) => Container(
      width: 44, height: 44,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Center(child: PhosphorIcon(i, size: 22, color: fg)),
    );

    return Column(children: [
      card(
        key: const ValueKey('profile-sell-whatsapp'),
        bg: c.successLight,
        line: AppColors.greenSoft,
        icon: square(AppColors.primary, PhosphorIconsFill.whatsappLogo, AppColors.secondary),
        title: Row(children: [
          Flexible(child: Text(tr.profSellOnWhatsApp, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600))),
          const Gap(8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(6)),
            child: Text(tr.profNewTag, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
        ]),
        sub: tr.profSellOnWhatsAppSub,
        end: PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: c.grey600),
        // ws1 (start) with no live shop, ws0 (the seller home) with one. Cleer on WhatsApp stays under More there.
        onTap: () => guestGuard(context, ref, () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SellOnWhatsAppScreen()))),
      ),
      const Gap(12),
      card(
        key: const ValueKey('profile-business-tools'),
        bg: c.white,
        line: c.outline,
        icon: square(AppColors.brandTint, PhosphorIconsFill.briefcase, AppColors.secondary),
        title: Text(tr.profBizToolsCard, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
        sub: tr.profBizToolsCardSub,
        end: Container(
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(color: c.grayComponent, borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(tr.profAutopilot, style: context.typo.labelMedium),
            saving.value
                ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.secondary)))
                : Switch.adaptive(
                    key: const ValueKey('profile-autopilot-switch'),
                    value: on,
                    onChanged: setAll,
                    activeTrackColor: AppColors.brandDeep,
                  ),
          ]),
        ),
        onTap: () => const BusinessToolsRoute().push(context),
      ),
      const Gap(12),
      const SellFreeCard(),
    ]);
  }
}

/// A Profile group, folded until tapped, with how many items it holds (prototype v2).
class _FoldGroup extends StatefulWidget {
  const _FoldGroup({super.key, required this.title, required this.items});
  final String title;
  final List<_Item> items;
  @override
  State<_FoldGroup> createState() => _FoldGroupState();
}

class _FoldGroupState extends State<_FoldGroup> {
  bool open = false;
  @override
  Widget build(BuildContext context) {
    final c = context.color;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.outline),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(children: [
          InkWell(
            onTap: () => setState(() => open = !open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
              child: Row(children: [
                Expanded(child: Text(widget.title, style: context.typo.titleSmall)),
                Text(tr.profGroupItems(widget.items.length), style: context.typo.bodySmall.copyWith(color: c.grey600)),
                const Gap(8),
                AnimatedRotation(
                  turns: open ? .5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: PhosphorIcon(PhosphorIconsBold.caretDown, size: 16, color: c.grey600),
                ),
              ]),
            ),
          ),
          if (open)
            for (final m in widget.items) ...[
              Divider(height: 1, color: c.grayComponent),
              _MenuRow(item: m),
            ],
        ]),
      ),
    );
  }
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
    child: ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Column(
        children: [
          for (final (i, w) in children.indexed) ...[
            if (i > 0) Divider(height: 1, color: context.color.grayComponent),
            w,
          ],
        ],
      ),
    ),
  );
}

class _Item {
  const _Item(
    this.icon,
    this.label,
    this.sub,
    this.bg,
    this.fg,
    this.onTap, {
    this.toggle,
    this.onToggle,
    this.key,
  });
  final Key? key;
  final PhosphorIconData icon;
  final String label, sub;
  final Color bg, fg;
  final VoidCallback? onTap;
  final bool? toggle;
  final ValueChanged<bool>? onToggle;
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.item});
  final _Item item;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap:
        item.onTap ??
        (item.onToggle == null
            ? null
            : () => item.onToggle!(!(item.toggle ?? false))),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: item.bg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: PhosphorIcon(item.icon, size: 18, color: item.fg),
            ),
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.label,
                  style: context.typo.bodyMedium.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (item.sub.isNotEmpty)
                  Text(
                    item.sub,
                    style: context.typo.bodySmall.copyWith(
                      color: context.color.grey600,
                    ),
                  ),
              ],
            ),
          ),
          if (item.toggle != null)
            Switch.adaptive(
              key: item.key,
              value: item.toggle!,
              onChanged: item.onToggle,
              activeTrackColor: AppColors.brandDeep,
            )
          else
            PhosphorIcon(
              PhosphorIconsBold.caretRight,
              size: 14,
              color: context.color.grey500,
            ),
        ],
      ),
    ),
  );
}

/// Close account: the exit survey with its offers. Opened from Profile and from Data & privacy.
Future<void> showCloseAccountSheet(BuildContext context, WidgetRef ref) => CustomBottomSheet.show(
  context: context,
  scrollable: true,
  child: ExitSurveySheet(
    onPause: () => _account(context, ref, 'pause', null, signOut: true),
    // The server checks the password before anything changes (account-action `close`).
    onCloseAnyway: (reason, password, code) async {
      final r = await ref.read(kycRepositoryProvider).accountAction('close', {
        if (reason != null) 'reason': _exitReasonCode(reason),
        'password': password,
        'totp': ?code,
      });
      return r.fold((_) => null, accountActionErrorText);
    },
    onClosed: () async {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(accountActionResultText('close'))));
      await ref.read(logOutViewModelProvider.notifier).logOut();
    },
    // Logged quietly: the person is on their way to the support chat, so there is nothing to show or wait for.
    onContactSupport: (reason) => unawaited(
      ref.read(kycRepositoryProvider).accountAction('contactSupport', {'reason': _exitReasonCode(reason)}).then<void>((_) {}, onError: (_) {}),
    ),
    // A real review request: the team gets a case and the customer's chat moves to a person.
    onRequestReview: () async {
      final messenger = ScaffoldMessenger.maybeOf(context);
      final r = await ref.read(kycRepositoryProvider).accountAction('requestDisputeReview', {'reason': 'DISPUTE'});
      return r.fold((m) {
        messenger?.showSnackBar(SnackBar(content: Text(m['alreadyRequested'] == true ? tr.exitReviewAlreadyRequested : tr.exitReviewRequested)));
        return true;
      }, (f) {
        messenger?.showSnackBar(SnackBar(content: Text(accountActionErrorText(f))));
        return false;
      });
    },
  ),
);

/// What the app says for each account-action result, in the person's language (the server's sentence is English).
String accountActionResultText(String action) => switch (action) {
  'pause' => tr.exitResultPaused,
  'close' => tr.exitResultClosed,
  _ => tr.done,
};

/// Known account-action refusals in the app's words; anything else falls back to the usual error text.
String accountActionErrorText(Object f) => switch (failureCode(f)) {
  'ALREADY_CLAIMED' => tr.exitErrAlreadyClaimed,
  'NOT_ALLOWED' => tr.exitErrNotAllowed,
  'BALANCE_REMAINING' => tr.exitErrBalanceRemaining,
  'OPEN_AGREEMENTS' => tr.exitErrOpenDeals,
  'REQUEST_FAILED' => tr.exitErrRequestFailed,
  'WRONG_PASSWORD' => tr.closeAccountWrongPassword,
  _ => failureText(f),
};

/// ExitReason.rarelyUse → RARELY_USE, the form the account-action function expects.
String _exitReasonCode(Object reason) =>
    reason.toString().split('.').last.replaceAllMapped(RegExp(r'[A-Z]'), (m) => '_${m[0]}').toUpperCase();

/// v5 — exit survey actions (account-action function). Pausing signs the user out afterwards.
Future<void> _account(
  BuildContext context,
  WidgetRef ref,
  String action,
  Object? reason, {
  bool signOut = false,
}) async {
  final r = await ref.read(kycRepositoryProvider).accountAction(action, {
    if (reason != null) 'reason': _exitReasonCode(reason),
  });
  if (!context.mounted) return;
  r.fold(
    (m) async {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(accountActionResultText(action))),
      );
      if (signOut) await ref.read(logOutViewModelProvider.notifier).logOut();
    },
    (f) => ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(accountActionErrorText(f)))),
  );
}


/// Language choice. Partial drafts fall back to English for anything not yet translated.
Future<void> showLanguagePicker(BuildContext context, WidgetRef ref) => showModalBottomSheet<void>(
      context: context,
      builder: (c) {
        final current = ref.read(appLanguageProvider)?.languageCode;
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text(tr.languagePhone), trailing: current == null ? const Icon(Icons.check) : null, onTap: () { Navigator.pop(c); ref.read(appLanguageProvider.notifier).choose(null); }),
            for (final (code, name) in appLanguages)
              ListTile(title: Text(name), trailing: current == code ? const Icon(Icons.check) : null, onTap: () { Navigator.pop(c); ref.read(appLanguageProvider.notifier).choose(code); }),
            Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), child: Text(tr.languageBetaNote, style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey600))),
          ]),
        );
      },
    );
