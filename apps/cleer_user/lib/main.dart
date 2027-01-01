import 'package:cleer/ui/core/accessibility/reading_settings.dart';
import 'package:cleer/config/app_version_gate.dart';
import 'package:cleer/app.dart';
import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/config/amplify_setup.dart';
import 'package:cleer/config/sentry_privacy.dart';
import 'package:cleer/config/push_notifications_config.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

Future<void> main() async {
  SentryWidgetsFlutterBinding.ensureInitialized();
  GoRouter.optionURLReflectsImperativeAPIs = true;
  usePathUrlStrategy();
  // A release build that was never told its environment must not run as live by default.
  if (AppConfig.isMissingInRelease) {
    runApp(const BuildNotConfiguredApp());
    return;
  }
  runApp(const StartupLoadingApp());
  await configureAmplify().timeout(
    const Duration(seconds: 8),
    onTimeout: () => debugPrint('Amplify startup timed out'),
  );
  registerBackgroundNotificationHandler();
  await loadSavedLanguage().timeout(
    const Duration(seconds: 5),
    onTimeout: () {},
  );
  await loadReadingSettings().timeout(
    const Duration(seconds: 5),
    onTimeout: () {},
  );
  // A build without SENTRY_DSN has reporting off. Sentry.init throws "DSN is required" when given none, and that
  // stopped main() here: the iPhone app stayed on the loading spinner (TestFlight testing builds have no DSN).
  // Reporting is optional, so nothing it does may stop the app from opening.
  final sentryDsn = const String.fromEnvironment('SENTRY_DSN');
  if (sentryDsn.isNotEmpty) {
    try {
      await SentryFlutter.init((options) {
        options.dsn = sentryDsn;
        options.sendDefaultPii = false;
        options.attachScreenshot = false;
        options.attachViewHierarchy = false;
        options.enableLogs = false;
        options.replay.sessionSampleRate = 0;
        options.replay.onErrorSampleRate = 0;
        options.tracesSampleRate = 0.05;
        options.profilesSampleRate = 0;
        options.environment = AppConfig.environment;
        // Screen loads (time to first frame per page, via the router's SentryNavigatorObserver), app start on phones
        // and slow/frozen frames are recorded by sentry_flutter's defaults for the 5% of sessions traced above.
        // Nothing personal goes with them or with errors: route values, page queries, numbers and emails are removed.
        applySentryPrivacy(options);
      }).timeout(const Duration(seconds: 5), onTimeout: () {});
    } catch (e) {
      debugPrint('Sentry startup failed: $e');
    }
  }
  final container = ProviderContainer(observers: [CleerSentryObserver()]);
  runApp(
    SentryWidget(
      child: UncontrolledProviderScope(container: container, child: MainApp()),
    ),
  );
}
