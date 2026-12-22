import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/services/session_guard.dart';
import 'package:cleer/domain/use_cases/push/push_notification_use_case.dart';
import 'package:cleer/routing/router.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/widgets/global_notification_listener.dart';
import 'package:cleer/ui/support/widgets/ava_button.dart' show AvaEdgeHandle;
import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/utils/keys.dart';
import 'package:flutter/material.dart';
import 'package:cleer/ui/core/localization/english_system_text.dart';
import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/ui/core/accessibility/reading_settings.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class MainApp extends ConsumerWidget {
  const MainApp._internal();

  static const instances = MainApp._internal();

  factory MainApp() => instances;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Initialise the push notification use case
    ref.watch(pushNotificationUseCaseProvider);
    // Signs this device out promptly when its sign-in was ended from another device.
    ref.watch(sessionGuardProvider);

    final locale = ref.watch(appLanguageProvider);
    final reading = ref.watch(readingSettingsProvider);
    return MaterialApp.router(
      scaffoldMessengerKey: scaffoldMessengerKey,
      locale: locale,
      // System widgets (date pickers, text selection) are in English: Flutter has none of the app's other
      // languages, and carrying its ~80 keeps the web app over its size limit (english_system_text.dart).
      localizationsDelegates: const [
        TrDelegate(),
        EnglishMaterialLocalizationsDelegate(),
        EnglishCupertinoLocalizationsDelegate(),
        EnglishWidgetsLocalizationsDelegate(),
        FallbackLocalizationsDelegate(UiLocalizations.delegate),
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      themeMode: ThemeMode.system,
      theme: appThemeFor(AppTheme.lightTheme, reading),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) {
        // Screens read text through `tr`, so rebuild them all when the language changes.
        // "Bigger text and buttons" (Profile → Language) raises the text size everywhere, never below the phone's own.
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: appTextScaler(media.textScaler, reading),
          ),
          child: KeyedSubtree(
            key: ValueKey(locale?.languageCode ?? 'device'),
            // Ava's tab on the right edge of every signed-in page, above whatever page is open (ava_button.dart).
            child: GlobalNotificationListener(child: Stack(children: [child!, const AvaEdgeHandle()])),
          ),
        );
      },
    );
  }
}
