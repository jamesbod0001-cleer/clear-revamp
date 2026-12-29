import 'package:cleer/ui/core/widgets/dead_end.dart';
import 'package:cleer/routing/safe_path.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/go_router_refresh_notifier.dart';
import 'package:cleer/routing/pending_route_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/support/widgets/ava_button.dart' show PopupCountObserver;
import 'package:cleer/ui/whatsapp_selling/ws11_routes.dart' show wsDeskRoutes;
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/quick_unlock/widgets/quick_unlock_screen.dart';
import 'package:cleer/ui/auth/verify_phone_number/models/verification_details.dart';
import 'package:cleer_ui/utils/keys.dart';
import 'package:cleer_ui/widgets/motion/cleer_motion_gallery.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:go_router/go_router.dart';
import 'package:cleer/ui/payment_links/guest/guest_checkout_screens.dart'
    show GuestOrderScreen;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

part 'router.g.dart';

/// The debug-only page of motion parts (packages/cleer_ui). The route exists in debug builds only.
const String debugMotionPath = '/debug/motion';

/// v5 full replacement. Adds: guest preview, quick unlock, public /p /s /verify_link deep links.
@riverpod
GoRouter router(Ref ref) {
  final authNotifier = ref.watch(goRouterRefreshProvider);

  late final GoRouter router;
  return router = GoRouter(
    navigatorKey: cleerNavigatorKey,
    // Sheets and dialogs opened over full pages count too, so Ava's tab steps aside for them (ava_button.dart).
    observers: [SentryNavigatorObserver(), PopupCountObserver()],
    // Do not make the splash the initial route. Its auth check is allowed to
    // remain loading on a cold start; landing on onboarding prevents that
    // state from trapping the app while auth is retried in the background.
    initialLocation: '/onboarding',
    refreshListenable: authNotifier,
    debugLogDiagnostics: kDebugMode,
    routes: [
      ...$appRoutes,
      // The WhatsApp seller desk: offers, chats, orders, more and alerts (prototype v2 ws7–ws12).
      ...wsDeskRoutes,
      // A guest buyer's own order page, the link in their texts (pay without an account, shared/guest-texts.ts).
      GoRoute(
        path: '/o/:code',
        builder: (context, state) => GuestOrderScreen(
          shortCode: state.pathParameters['code'] ?? '',
          trackKey: state.uri.queryParameters['k'] ?? '',
        ),
      ),
      // Every motion part in every state. Debug builds only: a release build has no such page.
      if (kDebugMode) GoRoute(path: debugMotionPath, builder: (context, state) => const CleerMotionGallery()),
      GoRoute(
        path: NotFoundScreen.path,
        builder: (context, state) => const NotFoundScreen(),
      ),
    ],
    onException: (context, state, router) {
      if (state.uri.path.contains('close_payment.html')) return;
      // Only an address the app doesn't have gets the not-found page; any other routing error goes Home as before.
      final unknown = '${state.error}'.contains('no routes for location');
      router.go(unknown ? NotFoundScreen.path : HomeRoute().location);
    },
    redirect: (context, state) {
      final authStateValue = ref.read(authUseCaseProvider);
      final authState = authStateValue.value;
      final path = state.uri.path;
      // Never allow the root splash route to become the cold-start destination.
      // Restoration, launch URLs and stale navigation state can otherwise return
      // to "/" even after initialLocation/onboarding and leave auth checking.
      if (path == '/' || path == const SplashRoute().location) {
        return '/onboarding';
      }
      // A mistyped address says so in every sign-in state, instead of quietly landing on onboarding or Home.
      if (path != NotFoundScreen.path &&
          router.configuration.findMatch(state.uri).isError)
        return NotFoundScreen.path;
      final intentPath = safeInternalPath(
        state.uri.queryParameters['redirect-to'] ??
            state.uri.queryParameters['redirectTo'],
      );
      // The code page is handed its details in memory. After a reload or a direct visit they are gone, so start again
      // from Create account rather than open a page that cannot be built.
      if (path.startsWith('/verify_phone') &&
          state.extra is! VerificationDetails) {
        return CreateAccountRoute(redirectTo: intentPath).location;
      }
      final pendingRoute = ref.read(pendingRouteProvider);
      final guest = ref.read(guestModeProvider);

      const onboardingPath = '/onboarding';
      const createPasswordPath = '/create_password';
      const successPath = '/registration_success';

      // v6: /policy/:key and /t/:token (trusted person) are public in every auth state.
      bool isDeepLink(String p) =>
          p.startsWith('/a/') ||
          p.startsWith('/pod/') ||
          // A rider's pay-at-the-door page: riders have no Cleer account.
          p.startsWith('/door/') ||
          p.startsWith('/p/') ||
          p.startsWith('/s/') ||
          p.startsWith('/r/') ||
          p == '/verify_link' ||
          p == '/nearby' ||
          p == '/pay' ||
          p == '/check' ||
          p == NotFoundScreen.path ||
          (kDebugMode && p == debugMotionPath) ||
          p.startsWith('/policy/') ||
          p.startsWith('/t/') ||
          p.startsWith('/o/') ||
          // The connect-WhatsApp page asks a signed-out visitor to sign in and comes back to itself.
          p.startsWith('/w/');
      // v6: abroad sign-up. /signup/abroad is public; its bank + secure steps run after sign-in (need a verified ID).
      bool isAbroadSetup(String p) => p.startsWith('/signup/abroad/');
      bool isPublicPath(String p) =>
          p == onboardingPath ||
          // The look-around intro, opened by onboarding's "Look around" button. Without it here a visitor was sent
          // straight back to onboarding and the button seemed to do nothing.
          p == const PreviewRoute().location ||
          p == '/unlock' ||
          p.startsWith('/login') ||
          p.startsWith('/create_account') ||
          p.startsWith('/verify_phone') ||
          p.startsWith(createPasswordPath) ||
          p == '/signup/abroad' ||
          isDeepLink(p);
      bool isShellPath(String p) =>
          p.startsWith('/home') ||
          p.startsWith('/agreements') ||
          p.startsWith('/profile') ||
          p.startsWith('/activity');

      // --- initialising ---
      if (authStateValue.isLoading ||
          authState == null ||
          authState is Unknown) {
        // Preserve public URLs across the initial authentication check.
        if (isDeepLink(path) || (isPublicPath(path) && path != '/unlock'))
          return null;
        if (path == const SplashRoute().location) return null;
        // Remember where a reload or direct link was heading, so a signed-in user returns there and not to Home.
        return Uri(
          path: const SplashRoute().location,
          queryParameters: {'redirect-to': state.uri.toString()},
        ).toString();
      }

      final isAuthenticated = authState.isAuthenticated;
      final isReadyForHome = authState.isFullyAuthenticated;

      // --- signed out ---
      if (!isAuthenticated) {
        if (isPublicPath(path)) return null;
        // A link to one deal (from WhatsApp, an email or a notification) signs in and comes back to that deal, with its
        // ?action=pay|release|receipt or ?tab=delivery kept. Also after the splash check on a fresh page load.
        final dealLink = path == const SplashRoute().location
            ? intentPath
            : state.uri.toString();
        if (!guest &&
            dealLink != null &&
            dealLink.startsWith('/agreements/details/')) {
          return LoginRoute(redirectTo: dealLink).location;
        }
        if (guest &&
            (path == const BusinessToolsRoute().location ||
                path == const BusinessBooksRoute().location)) {
          return ProfileRoute().location;
        }
        if (guest && isShellPath(path))
          return null; // look-around mode with sample data
        return onboardingPath;
      }

      // --- creating account ---
      if (!isReadyForHome) {
        const verifyIdPath = '/signup/verify_id';
        // The ID check compares the ID with the name on the account, which is only entered with the password.
        final nameNotEntered =
            authState is SignedIn && authState.requiresPasswordSetup;
        if ((path == verifyIdPath && !nameNotEntered) || isAbroadSetup(path))
          return null;
        // The terms and privacy policy are linked from the Create password page and must open from it.
        if (path.startsWith('/policy/')) return null;
        // Identity verification may be deferred for accounts below the cumulative PHONE limit.
        final tier = ref.read(accountLimitProvider).value?.tier;
        final idDone = tier != null && tier != KycTier.phone;
        if (nameNotEntered) {
          if (path == createPasswordPath) return null;
          if (ref.read(abroadSignupProvider) != null)
            return BankCheckRoute(redirectTo: intentPath).location;
          final phone = authState.identity?.phoneNumber ?? '';
          return CreatePasswordRoute(
            phoneNumber: phone,
            redirectTo: intentPath,
          ).location;
        }
        // The welcome page's "Finish setting up" rows open these pages; without this they bounced straight back.
        if (authState is SignedIn &&
            !authState.requiresPasswordSetup &&
            (path == successPath || isSetupStepPath(path)))
          return null;
        // Abroad sign-up continues with the ₦50 bank check and device lock after the ID step.
        final passwordDone =
            authState is SignedIn && !authState.requiresPasswordSetup;
        final next = idDone || passwordDone ? successPath : verifyIdPath;
        if (intentPath != null && intentPath.isNotEmpty)
          return '$next?redirectTo=${Uri.encodeComponent(intentPath)}';
        return next;
      }

      // --- signed in: biometric quick unlock once per launch ---
      // If the setting can't be read, stay locked: the unlock screen always offers a password sign-in.
      final bioSetting = ref.read(biometricEnabledProvider);
      final bioOn = bioSetting.hasError || (bioSetting.value ?? false);
      if (bioOn && !ref.read(sessionUnlockedProvider) && path != '/unlock') {
        // The way out of a failed fingerprint: password sign-in and password reset stay open while locked.
        if (path.startsWith('/login')) return null;
        return QuickUnlockRoute(
          redirectTo: path == const SplashRoute().location
              ? null
              : state.uri.toString(),
        ).location;
      }

      if (pendingRoute != null) {
        Future.microtask(
          () => ref.read(pendingRouteProvider.notifier).consume(),
        );
        return pendingRoute;
      }
      if (isDeepLink(path) || isAbroadSetup(path)) return null;
      if (guest)
        Future.microtask(() => ref.read(guestModeProvider.notifier).exit());

      // The look-around intro is for visitors only; signed in, it would switch sample data on for a moment.
      final onGuestPage =
          path == const SplashRoute().location ||
          path == const PreviewRoute().location ||
          (isPublicPath(path) && path != '/unlock') ||
          path == successPath;
      if (onGuestPage)
        return (intentPath != null && intentPath.isNotEmpty)
            ? intentPath
            : HomeRoute().location;
      return null;
    },
  );
}
