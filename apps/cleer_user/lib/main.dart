import 'package:cleer/ui/core/accessibility/reading_settings.dart';
import 'package:cleer/config/app_version_gate.dart';
import 'package:cleer/app.dart';
import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/config/amplify_setup.dart';
import 'package:cleer/config/push_notifications_config.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:flutter/material.dart';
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
  await configureAmplify();
  if (await isUpdateRequired()) {
    runApp(const UpdateRequiredApp());
    return;
  }
  registerBackgroundNotificationHandler();
  await loadSavedLanguage();
  await loadReadingSettings();
  await SentryFlutter.init((options) {
    options.dsn = const String.fromEnvironment('SENTRY_DSN'); // Empty turns reporting off.
    // Payment app: no user data, screenshots or session replay leave the device.
    options.sendDefaultPii = false;
    options.attachScreenshot = false;
    options.attachViewHierarchy = false;
    options.enableLogs = false;
    options.replay.sessionSampleRate = 0;
    options.replay.onErrorSampleRate = 0;
    options.tracesSampleRate = 0.05;
    options.profilesSampleRate = 0;
    options.environment = AppConfig.environment;
  });
  // v5: warm biometric flag so the first router redirect can send to /unlock.
  final container = ProviderContainer(observers: [CleerSentryObserver()]);
  await container.read(biometricEnabledProvider.future).catchError((_) => false);
  runApp(
    SentryWidget(
      child: UncontrolledProviderScope(
        container: container,
        child: MainApp(),
      ),
    ),
  );
}
