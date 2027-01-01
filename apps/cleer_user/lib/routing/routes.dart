import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/ui/support/widgets/ava_button.dart'
    show PopupCountObserver;
import 'package:cleer/ui/whatsapp/connect_whatsapp_screen.dart'
    deferred as wa_connect;
import 'package:cleer/ui/whatsapp/whatsapp_pin_screen.dart'
    deferred as wa_pin;
import 'dart:async';
import 'package:cleer/ui/core/widgets/deferred_screen.dart';
import 'package:cleer/ui/badge/widgets/seller_badge_screen.dart'
    deferred as seller_badge;
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer/ui/trust/trust_screens.dart';
import 'package:cleer/ui/growth/growth_hub_screen.dart' deferred as growth_hub;
import 'package:cleer/ui/trust/score_history_screen.dart';
import 'package:cleer/ui/trust/complaint_screen.dart';
import 'package:cleer/ui/business/widgets/business_books_screen.dart'
    deferred as business_books;
import 'package:cleer/ui/business/widgets/business_tools_screen.dart'
    deferred as business_tools;
import 'package:cleer/ui/home/activity_timeline/widgets/activity_details_screen.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/ui/abroad/abroad_screens.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/abroad/abroad_signup_screens.dart'
    deferred as abroad_signup;
import 'package:cleer/ui/profile/account_security/widgets/signed_in_devices_screen.dart';
import 'package:cleer/ui/profile/account_security/widgets/shared_phone_screen.dart';
import 'package:cleer/ui/profile/account_security/widgets/change_phone_screen.dart'
    deferred as change_phone;
import 'package:cleer/ui/policies/policy_screens.dart'
    deferred as policies_page;
import 'package:cleer/ui/statements/statement_screens.dart'
    deferred as statements_page;
import 'package:cleer/ui/trusted/trusted_person_screens.dart'
    deferred as trusted_page;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/auth/quick_unlock/widgets/quick_unlock_screen.dart';
import 'package:cleer/ui/chat/widgets/agreement_chat_screen.dart'
    deferred as deal_chat;
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart'
    deferred as delivery_page;
import 'package:cleer/ui/delivery/widgets/door_pay.dart'
    deferred as door_pay;
import 'package:cleer/ui/disputes/widgets/dispute_screen.dart'
    deferred as dispute_page;
import 'package:cleer/ui/home/activity_timeline/widgets/activity_timeline_screen.dart';
import 'package:cleer/ui/kyb/widgets/business_verification_screen.dart'
    deferred as kyb_page;
import 'package:cleer/ui/kyc/widgets/verify_identity_screen.dart'
    deferred as verify_id;
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/ui/levels/widgets/proposed_levels_screen.dart';
import 'package:cleer/domain/providers/proposals/proposals_provider.dart'
    show proposedLevelsProvider;
import 'package:cleer/ui/payment_links/checkout/payment_link_checkout_screen.dart'
    deferred as link_checkout;
import 'package:cleer/ui/payment_links/pay_code/pay_code_entry_screen.dart'
    deferred as pay_code;
import 'package:cleer/ui/payment/rider_escrow_confirmation_screen.dart'
    deferred as rider_pod;
import 'package:cleer/ui/payment_links/widgets/payment_link_detail_screen.dart'
    deferred as link_detail;
import 'package:cleer/ui/payment_links/widgets/payment_links_screen.dart'
    deferred as payment_links;
import 'package:cleer/ui/storefront/widgets/wanted_near_you_screen.dart';
import 'package:cleer/ui/preview/preview_intro_screen.dart';
import 'package:cleer/ui/referrals/widgets/referral_landing_screen.dart';
import 'package:cleer/ui/referrals/widgets/referrals_screen.dart'
    deferred as referrals_page;
import 'package:cleer/ui/security/verify_link/verify_link_screen.dart'
    deferred as verify_link;
import 'package:cleer/ui/storefront/widgets/my_storefront_screen.dart'
    deferred as my_shop;
import 'package:cleer/ui/storefront/voice/ava_session.dart';
import 'package:cleer/ui/storefront/widgets/nearby_storefronts_screen.dart'
    deferred as nearby_shops;
import 'package:cleer/ui/security/scam_shield/scam_shield_screen.dart'
    deferred as scam_shield;
import 'package:cleer/ui/storefront/widgets/public_storefront_screen.dart'
    deferred as public_shop;
import 'package:cleer/ui/support/widgets/support_chat_screen.dart'
    deferred as support_chat;
import 'package:cleer/ui/wallet/widgets/wallet_screen.dart'
    deferred as wallet_page;
import 'package:cleer_core/models/agreement/agreement.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/accept_agreement_screen.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/agreement_details_screen.dart'
    deferred as deal_details;
import 'package:cleer/ui/agreements/agreements/widgets/agreements_screen.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/models/create_agreement_prefill.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/create_agreement_screen.dart'
    deferred as create_deal;
import 'package:cleer/ui/auth/add_email_address/widgets/add_email_address_screen.dart'
    deferred as add_email;
import 'package:cleer/ui/auth/change_password/widgets/change_password_screen.dart'
    deferred as change_password;
import 'package:cleer/ui/auth/create_account/widgets/create_account_screen.dart';
import 'package:cleer/ui/auth/create_password/widgets/create_password_screen.dart';
import 'package:cleer/ui/auth/forgot_password/widgets/forgot_password_screen.dart'
    deferred as forgot_password;
import 'package:cleer/ui/auth/login/widgets/login_screen.dart';
import 'package:cleer/ui/auth/registration_success/widgets/registration_success_screen.dart';
import 'package:cleer/ui/auth/verify_email_address/widgets/verify_email_address_screen.dart'
    deferred as verify_email;
import 'package:cleer/ui/auth/verify_phone_number/models/verification_details.dart';
import 'package:cleer/ui/auth/verify_phone_number/widgets/verify_phone_number_screen.dart';
import 'package:cleer/ui/core/navigation/app_navigation_shell.dart';
import 'package:cleer/ui/core/navigation/navigation_config.dart';
import 'package:cleer/ui/home/home/widgets/home_screen.dart';
import 'package:cleer/ui/onboarding/widgets/onboarding_screen.dart';
import 'package:cleer/ui/profile/account_security/widgets/account_security_screen.dart'
    deferred as account_security;
import 'package:cleer/ui/profile/manage_notifications/widgets/manage_notifications_screen.dart'
    deferred as notifications_page;
import 'package:cleer/ui/profile/payout_destination/widgets/payout_destination_screen.dart';
import 'package:cleer/ui/profile/profile/widgets/profile_screen.dart'
    deferred as profile_page;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;

part 'routes.g.dart';

/// v5 full replacement. Consolidates v2–v5 route additions. Every screen in the package is reachable from here.
/// Public paths (see router.dart isPublicPath): /onboarding /login /create_account /verify_phone /create_password
///   /a/:code /p/:handle/:slug /s/:handle /preview /unlock /verify_link

// ---------------- PUBLIC ----------------

@TypedGoRoute<SplashRoute>(path: '/')
class SplashRoute extends GoRouteData with $SplashRoute {
  final String? redirectTo;
  const SplashRoute({this.redirectTo});
  @override
  // Never render the auth-dependent splash for a cold launch. If stale
  // restoration or a launch URL still lands at "/", go straight to onboarding.
  Widget build(BuildContext context, GoRouterState state) {
    if (MediaQuery.sizeOf(context).width >= Breakpoints.tablet) {
      return CreateAccountRoute().build(context, state);
    }
    return const OnboardingScreen();
  }
}

@TypedGoRoute<OnboardingRoute>(path: '/onboarding')
class OnboardingRoute extends GoRouteData with $OnboardingRoute {
  const OnboardingRoute();
  @override
  String? redirect(BuildContext context, GoRouterState state) =>
      MediaQuery.sizeOf(context).width >= Breakpoints.tablet
      ? CreateAccountRoute().location
      : null;
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const OnboardingScreen();
}

// ---------------- v6 public routes ----------------
@TypedGoRoute<PolicyRoute>(path: '/policy/:docKey')
class PolicyRoute extends GoRouteData with $PolicyRoute {
  final String docKey;
  const PolicyRoute({required this.docKey});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      Consumer(builder: (context, ref, _) {
        // "Ask Ava about this" needs a signed-in account (the page is also open before sign-up).
        final signedIn = !ref.watch(guestModeProvider) && (ref.watch(authUseCaseProvider).value?.isFullyAuthenticated ?? false);
        return DeferredScreen(load: policies_page.loadLibrary, builder: () => policies_page.PolicyReaderScreen(
          docKey: docKey,
          onAskAva: signedIn ? () => openAvaWith(context, policies_page.policyAskAvaQuestion(docKey)) : null,
        ));
      });
}

@TypedGoRoute<TrustedLinkRoute>(path: '/t/:token')
class TrustedLinkRoute extends GoRouteData with $TrustedLinkRoute {
  final String token;
  const TrustedLinkRoute({required this.token});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: trusted_page.loadLibrary, builder: () => trusted_page.TrustedLinkScreen(token: token));
}

// The secure PIN page for WhatsApp customers: a one-time link for one money step. Public (no sign-in).
@TypedGoRoute<WhatsAppPinRoute>(path: '/w/pin/:token')
class WhatsAppPinRoute extends GoRouteData with $WhatsAppPinRoute {
  final String token;
  const WhatsAppPinRoute({required this.token});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: wa_pin.loadLibrary, builder: () => wa_pin.WhatsAppPinScreen(token: token));
}

// One-tap link sent on WhatsApp to connect that number to a Cleer account.
@TypedGoRoute<ConnectWhatsAppRoute>(path: '/w/:token')
class ConnectWhatsAppRoute extends GoRouteData with $ConnectWhatsAppRoute {
  final String token;
  const ConnectWhatsAppRoute({required this.token});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: wa_connect.loadLibrary, builder: () => wa_connect.ConnectWhatsAppScreen(token: token));
}

@TypedGoRoute<AbroadSignupRoute>(
  path: '/signup/abroad',
  routes: [
    TypedGoRoute<BankCheckRoute>(path: 'bank'),
    TypedGoRoute<SecureDeviceRoute>(path: 'secure'),
  ],
)
class AbroadSignupRoute extends GoRouteData with $AbroadSignupRoute {
  const AbroadSignupRoute();
  @override
  Widget build(
    BuildContext context,
    GoRouterState state,
  ) => DeferredScreen(load: abroad_signup.loadLibrary, builder: () => abroad_signup.AbroadDetailsScreen(
    // Abroad: password step signs up with abroadSignupProvider.cognitoAttributes (see HANDOFF v6 F4).
    onContinue: () => _abroadPassword(context, push: true),
    onUseNigerianNumber: () => context.pop(),
  ));
}

class BankCheckRoute extends GoRouteData with $BankCheckRoute {
  const BankCheckRoute({this.redirectTo});
  final String? redirectTo;
  @override
  Widget build(BuildContext context, GoRouterState state) => DeferredScreen(load: abroad_signup.loadLibrary, builder: () => abroad_signup.BankCheckScreen(
    onDone: () => SecureDeviceRoute(redirectTo: redirectTo).go(context),
  ));
}

class SecureDeviceRoute extends GoRouteData with $SecureDeviceRoute {
  const SecureDeviceRoute({this.redirectTo});
  final String? redirectTo;
  @override
  Widget build(BuildContext context, GoRouterState state) => DeferredScreen(load: abroad_signup.loadLibrary, builder: () => abroad_signup.SecureDeviceScreen(
    onDone: () => _abroadPassword(context, redirectTo: redirectTo),
  ));
}

/// Opens Create password for an abroad sign-up. The details typed on the first abroad step live only in memory, so a
/// web reload or a direct link to a later step finds none. That used to crash here; now the person is sent back to
/// the first abroad step to enter them again.
void _abroadPassword(
  BuildContext context, {
  String? redirectTo,
  bool push = false,
}) {
  final details = ProviderScope.containerOf(context).read(abroadSignupProvider);
  if (details == null) {
    const AbroadSignupRoute().go(context);
    return;
  }
  final next = CreatePasswordRoute(
    phoneNumber: details.e164,
    redirectTo: redirectTo,
  );
  push ? next.push(context) : next.go(context);
}

@TypedGoRoute<SignupVerifyIdentityRoute>(path: '/signup/verify_id')
class SignupVerifyIdentityRoute extends GoRouteData
    with $SignupVerifyIdentityRoute {
  final String? redirectTo;
  const SignupVerifyIdentityRoute({this.redirectTo});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: verify_id.loadLibrary, builder: () => verify_id.VerifyIdentityScreen(signup: true, redirectTo: redirectTo));
}

@TypedGoRoute<PreviewRoute>(path: '/preview')
class PreviewRoute extends GoRouteData with $PreviewRoute {
  const PreviewRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const PreviewIntroScreen();
}

@TypedGoRoute<QuickUnlockRoute>(path: '/unlock')
class QuickUnlockRoute extends GoRouteData with $QuickUnlockRoute {
  final String? redirectTo;
  const QuickUnlockRoute({this.redirectTo});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      QuickUnlockScreen(redirectTo: redirectTo);
}

@TypedGoRoute<LoginRoute>(
  path: '/login',
  routes: [TypedGoRoute<ForgotPasswordRoute>(path: 'forgot_password')],
)
class LoginRoute extends GoRouteData with $LoginRoute {
  final String? redirectTo;
  LoginRoute({this.redirectTo});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      LoginScreen(redirectTo: redirectTo);
}

class ForgotPasswordRoute extends GoRouteData with $ForgotPasswordRoute {
  ForgotPasswordRoute();
  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      MaterialPage<void>(
        key: state.pageKey,
        restorationId: state.pageKey.value,
        child: DeferredScreen(load: forgot_password.loadLibrary, builder: () => forgot_password.ForgotPasswordScreen()),
      );
}

@TypedGoRoute<CreateAccountRoute>(path: '/create_account')
class CreateAccountRoute extends GoRouteData with $CreateAccountRoute {
  final String? redirectTo;
  CreateAccountRoute({this.redirectTo});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      CreateAccountScreen(redirectTo: redirectTo);
}

@TypedGoRoute<VerifyPhoneRoute>(path: '/verify_phone')
class VerifyPhoneRoute extends GoRouteData with $VerifyPhoneRoute {
  final VerificationDetails $extra;
  final String? redirectTo;
  VerifyPhoneRoute({required this.$extra, this.redirectTo});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      VerifyPhoneNumberScreen(details: $extra, redirectTo: redirectTo);
}

@TypedGoRoute<CreatePasswordRoute>(path: '/create_password')
class CreatePasswordRoute extends GoRouteData with $CreatePasswordRoute {
  final String phoneNumber;
  final String? redirectTo;
  CreatePasswordRoute({required this.phoneNumber, this.redirectTo});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      CreatePasswordScreen(phoneNumber: phoneNumber, redirectTo: redirectTo);
}

@TypedGoRoute<RegistrationSuccessRoute>(path: '/registration_success')
class RegistrationSuccessRoute extends GoRouteData
    with $RegistrationSuccessRoute {
  final String? redirectTo;
  const RegistrationSuccessRoute({this.redirectTo});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const RegistrationSuccessScreen();
}

@TypedGoRoute<ChangePasswordRoute>(path: '/change_password')
class ChangePasswordRoute extends GoRouteData with $ChangePasswordRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: change_password.loadLibrary, builder: () => change_password.ChangePasswordScreen());
}

@TypedGoRoute<ChangePhoneRoute>(path: '/change_phone')
class ChangePhoneRoute extends GoRouteData with $ChangePhoneRoute {
  const ChangePhoneRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: change_phone.loadLibrary, builder: () => change_phone.ChangePhoneScreen());
}

@TypedGoRoute<AddEmailRoute>(path: '/add_email')
class AddEmailRoute extends GoRouteData with $AddEmailRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: add_email.loadLibrary, builder: () => add_email.AddEmailAddressScreen());
}

@TypedGoRoute<VerifyEmailRoute>(path: '/verify_email')
class VerifyEmailRoute extends GoRouteData with $VerifyEmailRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: verify_email.loadLibrary, builder: () => verify_email.VerifyEmailAddressScreen());
}

@TypedGoRoute<AcceptAgreementRoute>(path: '/a/:shortCode')
class AcceptAgreementRoute extends GoRouteData with $AcceptAgreementRoute {
  final String shortCode;
  final String? action;
  const AcceptAgreementRoute({required this.shortCode, this.action});
  @override
  Widget build(BuildContext context, GoRouterState state) {
    _prefetchDealPage();
    return AcceptAgreementScreen(shortCode: shortCode, action: action);
  }
}

bool _dealPagePrefetched = false;

/// On the web the deal page (where a deal link leads after paying) is a separate file. Fetch it quietly a few
/// seconds after the deal-link screen opens, so it is already here when the buyer gets there. Phones have it built in.
void _prefetchDealPage() {
  if (!kIsWeb || _dealPagePrefetched) return;
  _dealPagePrefetched = true;
  Timer(const Duration(seconds: 5), () => deal_details.loadLibrary().catchError((Object _) {}));
}

@TypedGoRoute<PaymentLinkCheckoutRoute>(path: '/p/:handle/:slug')
class PaymentLinkCheckoutRoute extends GoRouteData
    with $PaymentLinkCheckoutRoute {
  final String handle;
  final String slug;

  /// Where the buyer came from (video, picture, website, code, qr…), so the seller sees which share sells.
  final String? c;
  const PaymentLinkCheckoutRoute({
    required this.handle,
    required this.slug,
    this.c,
  });
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(
        load: link_checkout.loadLibrary,
        builder: () => link_checkout.PaymentLinkCheckoutScreen(
          handle: handle,
          slug: slug,
          channel: linkChannelFrom(c),
        ),
      );
}

/// PayBtn-5-Code: public page where a buyer types a pay code from a video, picture or flyer.
@TypedGoRoute<PayCodeRoute>(path: '/pay')
class PayCodeRoute extends GoRouteData with $PayCodeRoute {
  final String? code;
  const PayCodeRoute({this.code});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: pay_code.loadLibrary, builder: () => pay_code.PayCodeEntryScreen(initialCode: code));
}

/// The rider's pay-at-the-door page: public, no sign-in. The token opens only that deal (shared/door-pay.ts).
@TypedGoRoute<DoorRiderRoute>(path: '/door/:shortCode/:token')
class DoorRiderRoute extends GoRouteData with $DoorRiderRoute {
  final String shortCode;
  final String token;
  const DoorRiderRoute({required this.shortCode, required this.token});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: door_pay.loadLibrary, builder: () => door_pay.DoorRiderPage(shortCode: shortCode, token: token));
}

@TypedGoRoute<RiderEscrowConfirmationRoute>(path: '/pod/:shortCode')
class RiderEscrowConfirmationRoute extends GoRouteData
    with $RiderEscrowConfirmationRoute {
  final String shortCode;
  const RiderEscrowConfirmationRoute({required this.shortCode});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: rider_pod.loadLibrary, builder: () => rider_pod.RiderEscrowConfirmationScreen(shortCode: shortCode));
}

@TypedGoRoute<PublicStorefrontRoute>(path: '/s/:handle')
class PublicStorefrontRoute extends GoRouteData with $PublicStorefrontRoute {
  final String handle;
  const PublicStorefrontRoute({required this.handle});
  @override
  Widget build(BuildContext context, GoRouterState state) => DeferredScreen(
    load: public_shop.loadLibrary,
    builder: () => public_shop.PublicStorefrontScreen(
      handle: handle,
      fromBadge: state.uri.queryParameters['from'] == 'badge',
      listingId: state.uri.queryParameters['listing'],
      // The Buy link from Find carries when it was tapped: checkout starts by itself only just after, so coming
      // back to this page later (browser Back from the deal) does not start a second order.
      buyNow: buyLinkFresh(state.uri.queryParameters['buy']),
      bringToken: state.uri.queryParameters['b'],
      // Growth hub: the tagged share link this visit came from (?src=ig-bio), counted per tag by the server.
      srcTag: state.uri.queryParameters['src'],
    ),
  );
}

/// The seller's growth hub: results, brand profile, drafts, offers to opted-in buyers and tagged links.
@TypedGoRoute<GrowthHubRoute>(path: '/growth')
class GrowthHubRoute extends GoRouteData with $GrowthHubRoute {
  const GrowthHubRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: growth_hub.loadLibrary, builder: () => growth_hub.GrowthHubScreen());
}

@TypedGoRoute<NearbyStorefrontsRoute>(path: '/nearby')
class NearbyStorefrontsRoute extends GoRouteData with $NearbyStorefrontsRoute {
  const NearbyStorefrontsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) => DeferredScreen(
    load: nearby_shops.loadLibrary,
    builder: () => nearby_shops.NearbyStorefrontsScreen(
      initialQuery: state.uri.queryParameters['q'],
      initialArea: state.uri.queryParameters['area'],
      // From the home mic: what Ava worked out. Not in the address, so a reload or a shared link never replays it.
      ava: state.extra is AvaResult ? state.extra as AvaResult : null,
    ),
  );
}

/// cleerpayments.com/r/:code — remember the referral code, then show who the invite is from (Referral-Landing).
/// Someone already signed in has nothing to sign up for and goes Home.
@TypedGoRoute<ReferralLinkRoute>(path: '/r/:code')
class ReferralLinkRoute extends GoRouteData with $ReferralLinkRoute {
  final String code;
  const ReferralLinkRoute({required this.code});
  @override
  String? redirect(BuildContext context, GoRouterState state) {
    final container = ProviderScope.containerOf(context);
    container
        .read(pendingReferralCodeProvider.notifier)
        .set(code.toUpperCase());
    return container.read(authUseCaseProvider).value?.isAuthenticated == true
        ? HomeRoute().location
        : null;
  }

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ReferralLandingScreen(code: code.toUpperCase());
}

/// Scam shield: check a person, payment alerts, always-on protection.
@TypedGoRoute<ScamShieldRoute>(path: '/shield')
class ScamShieldRoute extends GoRouteData with $ScamShieldRoute {
  const ScamShieldRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: scam_shield.loadLibrary, builder: () => scam_shield.ScamShieldScreen());
}

/// "Buying from abroad": how a deal works when the buyer isn't in Nigeria. Its buttons open the normal Send funds flow
/// (pre-set for a trusted person in Nigeria from "Add a trusted person"); there is no separate product.
@TypedGoRoute<AbroadBuyingRoute>(path: '/abroad')
class AbroadBuyingRoute extends GoRouteData with $AbroadBuyingRoute {
  const AbroadBuyingRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const AbroadBuyingScreen();
}

/// The free checker anyone can open without an account (shared as cleerpayments.com/check).
@TypedGoRoute<ScamCheckRoute>(path: '/check')
class ScamCheckRoute extends GoRouteData with $ScamCheckRoute {
  const ScamCheckRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: scam_shield.loadLibrary, builder: () => scam_shield.ScamShieldScreen(publicChecker: true));
}

@TypedGoRoute<VerifyLinkRoute>(path: '/verify_link')
class VerifyLinkRoute extends GoRouteData with $VerifyLinkRoute {
  const VerifyLinkRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: verify_link.loadLibrary, builder: () => verify_link.VerifyLinkScreen());
}

// ---------------- SHELL ----------------

@TypedStatefulShellRoute<ShellRouteData>(
  branches: [
    TypedStatefulShellBranch<HomeBranch>(
      routes: [
        TypedGoRoute<HomeRoute>(
          path: '/home',
          routes: [
            TypedGoRoute<ActivityTimelineRoute>(path: 'activity_timeline'),
            TypedGoRoute<ActivityDetailRoute>(path: 'activity/:id'),
          ],
        ),
      ],
    ),
    TypedStatefulShellBranch<AgreementsBranch>(
      routes: [
        TypedGoRoute<AgreementsRoute>(
          path: '/agreements',
          routes: [
            TypedGoRoute<CreateAgreementRoute>(path: 'create_agreement/:type'),
            TypedGoRoute<AgreementDetailsRoute>(
              path: 'details/:id',
              routes: [
                TypedGoRoute<ReportIssueRoute>(path: 'report_issue'),
                TypedGoRoute<DeliveryRoute>(path: 'delivery'),
                TypedGoRoute<DoorPayRoute>(path: 'door_pay'),
                TypedGoRoute<DisputeRoute>(path: 'dispute'),
                TypedGoRoute<AgreementChatRoute>(path: 'chat'),
                TypedGoRoute<TrustedPersonRoute>(path: 'trusted'), // v6 F6
                TypedGoRoute<ReceiptRoute>(path: 'receipt'), // v6 F7
              ],
            ),
          ],
        ),
      ],
    ),
    TypedStatefulShellBranch<ProfileBranch>(
      routes: [
        TypedGoRoute<ProfileRoute>(
          path: '/profile',
          routes: [
            TypedGoRoute<PayoutDestinationRoute>(path: 'payout_destination'),
            TypedGoRoute<AccountSecurityRoute>(path: 'account_security'),
            TypedGoRoute<SignedInDevicesRoute>(path: 'devices'),
            TypedGoRoute<SharedPhoneRoute>(path: 'shared_phone'),
            TypedGoRoute<ManageNotificationsRoute>(
              path: 'manage_notifications',
            ),
            TypedGoRoute<TermsAndPoliciesRoute>(path: 'terms_and_policies'),
            TypedGoRoute<DataPrivacyRoute>(path: 'data_privacy'),
            TypedGoRoute<HelpSupportRoute>(path: 'help_support'),
            TypedGoRoute<ReferralsRoute>(path: 'referrals'),
            TypedGoRoute<PaymentLinksRoute>(
              path: 'payment_links',
              routes: [TypedGoRoute<PaymentLinkDetailRoute>(path: ':linkId')],
            ),
            TypedGoRoute<WalletRoute>(path: 'wallet'),
            TypedGoRoute<LevelsRoute>(path: 'levels'),
            TypedGoRoute<TrustScoreRoute>(
              path: 'trust_score',
            ), // pushes for "Your trust score went down"
            TypedGoRoute<WhereMoneyIsRoute>(path: 'money_safety'),
            TypedGoRoute<FeesDeadlinesRoute>(path: 'fees'),
            TypedGoRoute<ComplaintRoute>(path: 'complaint'),
            TypedGoRoute<SellerBadgeRoute>(path: 'badge'),
            TypedGoRoute<VerifyIdentityRoute>(path: 'verify_id'),
            TypedGoRoute<BusinessVerificationRoute>(path: 'verify_business'),
            TypedGoRoute<StorefrontRoute>(path: 'storefront'),
            TypedGoRoute<WantedNearYouRoute>(path: 'wanted'),
            TypedGoRoute<BusinessToolsRoute>(
              path: 'business',
              routes: [TypedGoRoute<BusinessBooksRoute>(path: 'books')],
            ),
            TypedGoRoute<StatementsRoute>(
              path: 'statements',
              routes: [TypedGoRoute<StatementRoute>(path: ':month')],
            ), // v6 F7
          ],
        ),
      ],
    ),
    TypedStatefulShellBranch<ActivityBranch>(
      routes: [TypedGoRoute<ActivityTabRoute>(path: '/activity')],
    ),
  ],
)
class ShellRouteData extends StatefulShellRouteData {
  const ShellRouteData();
  @override
  Widget builder(
    BuildContext context,
    GoRouterState state,
    StatefulNavigationShell navigationShell,
  ) => AppNavigationShell(
    navigationShell: navigationShell,
    destinations: NavigationConfig.getDestinations(context),
  );
}

class HomeBranch extends StatefulShellBranchData {
  const HomeBranch();
  static final List<NavigatorObserver> $observers = [PopupCountObserver()];
}

class AgreementsBranch extends StatefulShellBranchData {
  const AgreementsBranch();
  static final List<NavigatorObserver> $observers = [PopupCountObserver()];
}

class ProfileBranch extends StatefulShellBranchData {
  const ProfileBranch();
  static final List<NavigatorObserver> $observers = [PopupCountObserver()];
}

class ActivityBranch extends StatefulShellBranchData {
  const ActivityBranch();
  static final List<NavigatorObserver> $observers = [PopupCountObserver()];
}

class HomeRoute extends GoRouteData with $HomeRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) => HomeScreen();
}

class ActivityTimelineRoute extends GoRouteData with $ActivityTimelineRoute {
  const ActivityTimelineRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ActivityTimelineScreen();
}

class ActivityTabRoute extends GoRouteData with $ActivityTabRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ActivityTimelineScreen();
}

class AgreementsRoute extends GoRouteData with $AgreementsRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const AgreementsScreen();
}

class CreateAgreementRoute extends GoRouteData with $CreateAgreementRoute {
  final AgreementType type;

  /// True from "Buying at home from abroad?": the receiver-in-Nigeria choice is pre-set.
  final bool abroad;

  /// From Find a product, "They have it, set up payment": the item and the shop's (public, Google) number are filled
  /// in, and [req] / [shop] link the deal back to the buyer's request so its reminders follow the deal.
  final String? item;
  final String? to;
  final String? req;
  final String? shop;

  /// From Home's "Pay again": the finished deal to repeat, and the seller's first name and initials as Home showed
  /// them. The server checks the deal is the buyer's and finished cleanly, and sends the new one to that seller.
  final String? again;
  final String? againName;
  final String? againIni;
  CreateAgreementRoute({
    required this.type,
    this.abroad = false,
    this.item,
    this.to,
    this.req,
    this.shop,
    this.again,
    this.againName,
    this.againIni,
  });
  @override
  Widget build(BuildContext context, GoRouterState state) => DeferredScreen(
    load: create_deal.loadLibrary,
    builder: () => create_deal.CreateAgreementScreen(
      type: type,
      abroad: abroad,
      prefill: item == null && to == null && again == null
          ? null
          : CreateAgreementPrefill(
              item: item,
              phone: to,
              requestId: req,
              shopKey: shop,
              repeatOf: again,
              repeatName: againName,
              repeatInitials: againIni,
            ),
    ),
  );
}

class AgreementDetailsRoute extends GoRouteData with $AgreementDetailsRoute {
  final String id;
  final Agreement? $extra;

  /// From links sent outside the app (WhatsApp): `pay`, `release` or `receipt` opens that step once; `tab=delivery` opens tracking.
  final String? action;
  final String? tab;
  AgreementDetailsRoute({required this.id, this.$extra, this.action, this.tab});
  @override
  Widget build(BuildContext context, GoRouterState state) => DeferredScreen(
    load: deal_details.loadLibrary,
    builder: () => deal_details.AgreementDetailsScreen(
      agreementId: id,
      initialAgreement: $extra,
      linkAction: action,
      linkTab: tab,
      linkVisit: state.pageKey.value,
    ),
  );
}

class ReportIssueRoute extends GoRouteData with $ReportIssueRoute {
  final String id;
  final Agreement? $extra;
  const ReportIssueRoute({required this.id, this.$extra});
  @override
  // v5: every "Report issue" entry now opens the dispute flow (server sets respondent, 48h deadline, release block).
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: dispute_page.loadLibrary, builder: () => dispute_page.DisputeScreen(agreementId: id));
}

class DeliveryRoute extends GoRouteData with $DeliveryRoute {
  final String id;
  const DeliveryRoute({required this.id});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: delivery_page.loadLibrary, builder: () => delivery_page.DeliveryScreen(agreementId: id));
}

/// The seller's "Take payment at the door" screen (pay on delivery by QR).
class DoorPayRoute extends GoRouteData with $DoorPayRoute {
  final String id;
  const DoorPayRoute({required this.id});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: door_pay.loadLibrary, builder: () => door_pay.DoorPayScreen(agreementId: id));
}

class DisputeRoute extends GoRouteData with $DisputeRoute {
  final String id;
  /// A reason to start the report with (?reason=identity_mismatch from the IMEI/VIN check). The person can change it.
  final String? reason;
  const DisputeRoute({required this.id, this.reason});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: dispute_page.loadLibrary, builder: () => dispute_page.DisputeScreen(agreementId: id, initialReason: reason));
}

class AgreementChatRoute extends GoRouteData with $AgreementChatRoute {
  final String id;
  const AgreementChatRoute({required this.id});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: deal_chat.loadLibrary, builder: () => deal_chat.AgreementChatScreen(agreementId: id));
}

// ---------------- v6 nested routes ----------------
class TrustedPersonRoute extends GoRouteData with $TrustedPersonRoute {
  final String id;
  final Agreement? $extra;
  const TrustedPersonRoute({required this.id, this.$extra});
  @override
  Widget build(BuildContext context, GoRouterState state) {
    if ($extra != null) {
      return DeferredScreen(load: trusted_page.loadLibrary, builder: () => trusted_page.TrustedPersonSetupScreen(agreement: $extra!));
    }
    return Consumer(
      builder: (context, ref, _) {
        final agreement = ref.watch(agreementDetailsProvider(id));
        return agreement.when(
          data: (value) => DeferredScreen(load: trusted_page.loadLibrary, builder: () => trusted_page.TrustedPersonSetupScreen(agreement: value)),
          loading: () => const Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: AppColors.secondary),
            ),
          ),
          error: (_, _) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => ref.invalidate(agreementDetailsProvider(id)),
                child: const Text('Couldn’t load this deal. Try again.'),
              ),
            ),
          ),
        );
      },
    );
  }
}

class ReceiptRoute extends GoRouteData with $ReceiptRoute {
  final String id;
  final String counterparty;
  const ReceiptRoute({required this.id, this.counterparty = ''});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: statements_page.loadLibrary, builder: () => statements_page.ReceiptScreen(agreementId: id, counterpartyName: counterparty));
}

class StatementsRoute extends GoRouteData with $StatementsRoute {
  const StatementsRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) => DeferredScreen(
    load: statements_page.loadLibrary,
    builder: () => statements_page.StatementsScreen(
      onOpenMonth: (m) => StatementRoute(month: m).push(context),
      onOpenReceipt: (id, who) => ReceiptRoute(id: id, counterparty: who).push(context),
    ),
  );
}

class StatementRoute extends GoRouteData with $StatementRoute {
  final String month;
  const StatementRoute({required this.month});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: statements_page.loadLibrary, builder: () => statements_page.StatementScreen(month: month));
}

class ProfileRoute extends GoRouteData with $ProfileRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: profile_page.loadLibrary, builder: () => profile_page.ProfileScreen());
}

class PayoutDestinationRoute extends GoRouteData with $PayoutDestinationRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      PayoutDestinationScreen();
}

class AccountSecurityRoute extends GoRouteData with $AccountSecurityRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: account_security.loadLibrary, builder: () => account_security.AccountSecurityScreen());
}

class SignedInDevicesRoute extends GoRouteData with $SignedInDevicesRoute {
  const SignedInDevicesRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SignedInDevicesScreen();
}

class SharedPhoneRoute extends GoRouteData with $SharedPhoneRoute {
  const SharedPhoneRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SharedPhoneScreen();
}

class ManageNotificationsRoute extends GoRouteData
    with $ManageNotificationsRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: notifications_page.loadLibrary, builder: () => notifications_page.ManageNotificationsScreen());
}

class TermsAndPoliciesRoute extends GoRouteData with $TermsAndPoliciesRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      Consumer(builder: (context, ref, _) => DeferredScreen(load: policies_page.loadLibrary, builder: () => policies_page.PoliciesListScreen(
        onOpen: (k) => PolicyRoute(docKey: k).push(context),
        onEmailCopy: () => guestGuard(context, ref, () => emailPoliciesCopy(context, ref)),
      ))); // v6 F8
}

class DataPrivacyRoute extends GoRouteData with $DataPrivacyRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) => Consumer(
    // v6 F8
    builder: (context, ref, _) => DeferredScreen(load: policies_page.loadLibrary, builder: () => policies_page.PrivacyRouteBody(
      onReadPolicy: () => PolicyRoute(docKey: 'privacy').push(context),
      // Opens the same exit survey as Profile, right here.
      onCloseAccount: () async {
        await profile_page.loadLibrary();
        if (context.mounted) await profile_page.showCloseAccountSheet(context, ref);
      },
    )),
  );
}

/// v2: Help & support opens the AVA chat (FAQs stay reachable from its app bar).
class HelpSupportRoute extends GoRouteData with $HelpSupportRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: support_chat.loadLibrary, builder: () => support_chat.SupportChatScreen());
}

class ReferralsRoute extends GoRouteData with $ReferralsRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: referrals_page.loadLibrary, builder: () => referrals_page.ReferralsScreen());
}

class PaymentLinksRoute extends GoRouteData with $PaymentLinksRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: payment_links.loadLibrary, builder: () => payment_links.PaymentLinksScreen());
}

class PaymentLinkDetailRoute extends GoRouteData with $PaymentLinkDetailRoute {
  final String linkId;
  final PaymentLink? $extra;
  const PaymentLinkDetailRoute({required this.linkId, this.$extra});
  @override
  Widget build(BuildContext context, GoRouterState state) => DeferredScreen(load: link_detail.loadLibrary, builder: () => $extra != null
      ? link_detail.PaymentLinkDetailScreen(link: $extra!)
      // Deep link / refresh without $extra: look the link up from the user's list.
      : link_detail.PaymentLinkDetailLoader(linkId: linkId));
}

class WalletRoute extends GoRouteData with $WalletRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(
        load: wallet_page.loadLibrary,
        builder: () => wallet_page.kWalletEnabled ? wallet_page.WalletScreen() : wallet_page.WalletComingSoonScreen(),
      );
}

class WhereMoneyIsRoute extends GoRouteData with $WhereMoneyIsRoute {
  const WhereMoneyIsRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const WhereMoneyIsScreen();
}

class FeesDeadlinesRoute extends GoRouteData with $FeesDeadlinesRoute {
  const FeesDeadlinesRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const FeesDeadlinesScreen();
}

class ComplaintRoute extends GoRouteData with $ComplaintRoute {
  const ComplaintRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ComplaintScreen();
}

/// The trust score, its band and history, with "Ask for a review" (Trust-Change). Opened by a trust alert.
class TrustScoreRoute extends GoRouteData with $TrustScoreRoute {
  const TrustScoreRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ScoreHistoryScreen();
}

class LevelsRoute extends GoRouteData with $LevelsRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) => Consumer(
    builder: (context, ref, _) {
      final eligibility = ref.watch(storefrontEligibilityProvider).value;
      final current = cleerLevelOf(
        eligibility,
        ref.watch(accountLimitProvider).value?.tier,
      );
      // Back-5 levels proposal: shown only when it is switched on (CleerRules.levelPerksOn) and the server answered.
      final proposed = ref.watch(proposedLevelsProvider).value;
      if (proposed != null) return ProposedLevelsScreen(data: proposed);
      return LevelsScreen(
        current: current,
        completed: eligibility?.completedCount ?? 0,
      );
    },
  );
}

class SellerBadgeRoute extends GoRouteData with $SellerBadgeRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) => Consumer(
    builder: (context, ref, _) {
      final s = ref.watch(myStorefrontProvider).value;
      if (s == null) return DeferredScreen(load: my_shop.loadLibrary, builder: () => my_shop.MyStorefrontScreen());
      final initials = s.name
          .trim()
          .split(RegExp(r'\s+'))
          .take(2)
          .map((w) => w[0].toUpperCase())
          .join();
      final profile = ref.watch(sellerProfileProvider(s.handle)).value;
      return DeferredScreen(load: seller_badge.loadLibrary, builder: () => seller_badge.SellerBadgeScreen(
        storeName: s.name,
        initials: initials,
        storeUrl: s.url,
        trust: profile?.trust,
        completed: profile?.completed ?? 0,
        storeViews: s.views,
      ));
    },
  );
}

class VerifyIdentityRoute extends GoRouteData with $VerifyIdentityRoute {
  final String? redirectTo;
  VerifyIdentityRoute({this.redirectTo});
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: verify_id.loadLibrary, builder: () => verify_id.VerifyIdentityScreen(redirectTo: redirectTo));
}

class BusinessVerificationRoute extends GoRouteData
    with $BusinessVerificationRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: kyb_page.loadLibrary, builder: () => kyb_page.BusinessVerificationScreen());
}

class BusinessBooksRoute extends GoRouteData with $BusinessBooksRoute {
  const BusinessBooksRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: business_books.loadLibrary, builder: () => business_books.BusinessBooksScreen());
}

class BusinessToolsRoute extends GoRouteData with $BusinessToolsRoute {
  const BusinessToolsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) => DeferredScreen(
    load: business_tools.loadLibrary,
    builder: () => business_tools.BusinessToolsScreen(),
  );
}

/// For a seller: what buyers near their shop posted on Find a product, to answer with a price.
class WantedNearYouRoute extends GoRouteData with $WantedNearYouRoute {
  const WantedNearYouRoute();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const WantedNearYouScreen();
}

class StorefrontRoute extends GoRouteData with $StorefrontRoute {
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      DeferredScreen(load: my_shop.loadLibrary, builder: () => my_shop.MyStorefrontScreen(startAdd: state.uri.queryParameters['add']));
}

class ActivityDetailRoute extends GoRouteData with $ActivityDetailRoute {
  const ActivityDetailRoute({required this.id});
  final String id;
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ActivityDetailsScreen(id: id);
}

/// Whether a `buy=<time tapped, ms>` link was tapped in the last 20 seconds on this device.
bool buyLinkFresh(String? tapped, [DateTime? now]) {
  final at = int.tryParse(tapped ?? '');
  if (at == null) return false;
  final age = (now ?? DateTime.now()).millisecondsSinceEpoch - at;
  return age >= 0 && age <= 20000;
}


/// Opens the Ava chat and asks [question] at once ("Ask Ava about this" on a policy).
void openAvaWith(BuildContext context, String question) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => DeferredScreen(load: support_chat.loadLibrary, builder: () => support_chat.SupportChatScreen(initialMessage: question)),
    ));

/// Terms & policies → "Email me a copy": the list of documents with their links, to the verified email.
Future<void> emailPoliciesCopy(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final r = await runGrowth(ref.read(growthRepositoryProvider), 'policiesEmail');
    messenger?.showSnackBar(SnackBar(content: Text(tr.pfxPoliciesEmailed('${(r as Map?)?['email'] ?? ''}'))));
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(failureText(e))));
  }
}
