import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

/// The same delegate list as `MainApp`. Every wrapped delegate must load, in English when it lacks the language.
void main() {
  for (final locale in [const Locale('en', 'US'), const Locale('pcm'), const Locale('fr'), null]) {
    testWidgets('shared widget translations load for $locale', (tester) async {
      // Languages other than English are fetched on demand; fetch first so the first frame has them.
      await tester.runAsync(() => loadTr(locale ?? const Locale('en')));
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            TrDelegate(),
            FallbackLocalizationsDelegate(GlobalMaterialLocalizations.delegate),
            FallbackLocalizationsDelegate(GlobalCupertinoLocalizations.delegate),
            FallbackLocalizationsDelegate(GlobalWidgetsLocalizations.delegate),
            FallbackLocalizationsDelegate(UiLocalizations.delegate),
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.lightTheme,
          home: Scaffold(body: PhoneNumberTextFormField(controller: TextEditingController())),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('+234'), findsOneWidget);
      final context = tester.element(find.byType(PhoneNumberTextFormField));
      expect(UiLocalizations.of(context), isNotNull);
      expect(Localizations.of<CupertinoLocalizations>(context, CupertinoLocalizations), isNotNull);
      expect(Localizations.of<MaterialLocalizations>(context, MaterialLocalizations), isNotNull);
    });
  }
}
