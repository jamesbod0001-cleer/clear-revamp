import 'dart:async';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/router.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class StartupAuth extends AuthUseCase {
  final ready = Completer<AuthState>();
  @override
  FutureOr<AuthState> build() => ready.future;
}

void main() {
  for (final path in ['/login', '/signup/abroad', '/preview'])
    testWidgets('public $path survives startup and signed-out resolution', (
      tester,
    ) async {
      final auth = StartupAuth();
      final c = ProviderContainer(
        retry: (_, __) => null,
        overrides: [
          authUseCaseProvider.overrideWith(() => auth),
          biometricEnabledProvider.overrideWith((ref) async => false),
          accountLimitProvider.overrideWith(
            (ref) async => const AccountLimit(
              tier: KycTier.phone,
              limit: 10000,
              used: 0,
              remaining: 10000,
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      final router = c.read(routerProvider);
      router.go(path);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp.router(
            theme: AppTheme.lightTheme,
            localizationsDelegates: [
              const TrDelegate(), // as the app does; the generated delegate now fetches languages on demand
              ...AppLocalizations.localizationsDelegates,
              ...UiLocalizations.localizationsDelegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(router.routeInformationProvider.value.uri.path, path);
      auth.ready.complete(const AuthState.signedOut());
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(router.routeInformationProvider.value.uri.path, path);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
    });
}
