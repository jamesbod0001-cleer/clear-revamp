import 'package:cleer/routing/safe_path.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/go_router_refresh_notifier.dart';
import 'package:cleer/routing/pending_route_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/quick_unlock/widgets/quick_unlock_screen.dart';
import 'package:cleer_ui/utils/keys.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

part 'router.g.dart';

/// v5 full replacement. Adds: guest preview, quick unlock, public /p /s /verify_link deep links.
@riverpod
GoRouter router(Ref ref) {
  final authNotifier = ref.watch(goRouterRefreshProvider);

  return GoRouter(
    restorationScopeId: 'cleer-router',
    navigatorKey: cleerNavigatorKey,
    observers: [SentryNavigatorObserver()],
    initialLocation: const SplashRoute().location,
    refreshListenable: authNotifier,
    debugLogDiagnostics: kDebugMode,
    routes: $appRoutes,
    onException: (context, state, router) {
      if (state.uri.path.contains('close_payment.html')) return;
      router.go(HomeRoute().location);
    },
    redirect: (context, state) {
      final authStateValue = ref.read(authUseCaseProvider);
      final authState = authStateValue.value;
      final path = state.uri.path;
      final intentPath = safeInternalPath(
        state.uri.queryParameters['redirect-to'] ??
            state.uri.queryParameters['redirectTo'],
      );
      final pendingRoute = ref.read(pendingRouteProvider);
      final guest = ref.read(guestModeProvider);

      const onboardingPath = '/onboarding';
      const createPasswordPath = '/create_password';
      const successPath = '/registration_success';

      // v6: /policy/:key and /t/:token (trusted person) are public in every auth state.
      bool isDeepLink(String p) =>
          p.startsWith('/a/') ||
          p.startsWith('/p/') ||
          p.startsWith('/s/') ||
          p.startsWith('/r/') ||
          p == '/verify_link' ||
          p == '/nearby' ||
          p == '/check' ||
          p.startsWith('/policy/') ||
          p.startsWith('/t/');
      // v6: abroad sign-up. /signup/abroad is public; its bank + secure steps run after sign-in (need a verified ID).
      bool isAbroadSetup(String p) => p.startsWith('/signup/abroad/');
      bool isPublicPath(String p) =>
          p == onboardingPath ||
          p == '/preview' ||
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
        return path == const SplashRoute().location
            ? null
            : const SplashRoute().location;
      }

      final isAuthenticated = authState.isAuthenticated;
      final isReadyForHome = authState.isFullyAuthenticated;

      // --- signed out ---
      if (!isAuthenticated) {
        if (isPublicPath(path)) return null;
        if (guest && (path == const BusinessToolsRoute().location ||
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
        if (path == verifyIdPath || isAbroadSetup(path)) return null;
        // Identity verification may be deferred for accounts below the cumulative PHONE limit.
        final tier = ref.read(accountLimitProvider).value?.tier;
        final idDone = tier != null && tier != KycTier.phone;
        if (authState is SignedIn &&
            authState.requiresPasswordSetup &&
            path != verifyIdPath) {
          if (path == createPasswordPath) return null;
          if (ref.read(abroadSignupProvider) != null)
            return BankCheckRoute(redirectTo: intentPath).location;
          final phone = authState.identity?.phoneNumber ?? '';
          return CreatePasswordRoute(
            phoneNumber: phone,
            redirectTo: intentPath,
          ).location;
        }
        if (authState is SignedIn &&
            !authState.requiresPasswordSetup &&
            path == successPath)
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

      final onGuestPage =
          path == const SplashRoute().location ||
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
