import 'package:cleer/ui/core/localization/english_system_text.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Every language the app offers, plus a phone set to a language the app doesn't have.
  for (final locale in const [Locale('en', 'NG'), Locale('pcm'), Locale('yo'), Locale('ha'), Locale('ig'), Locale('fr')]) {
    testWidgets('system widgets have English text in $locale', (tester) async {
      late MaterialLocalizations material;
      late CupertinoLocalizations cupertino;
      late WidgetsLocalizations widgets;
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: [locale],
          localizationsDelegates: const [
            EnglishMaterialLocalizationsDelegate(),
            EnglishCupertinoLocalizationsDelegate(),
            EnglishWidgetsLocalizationsDelegate(),
          ],
          home: Builder(
            builder: (context) {
              material = MaterialLocalizations.of(context);
              cupertino = CupertinoLocalizations.of(context);
              widgets = WidgetsLocalizations.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(material.okButtonLabel, 'OK');
      expect(material.formatMediumDate(DateTime(2026, 12, 21)), 'Mon, Dec 21');
      expect(material.formatDecimal(1234567), '1,234,567');
      expect(cupertino.datePickerYear(2026), '2026');
      expect(widgets.textDirection, TextDirection.ltr);
    });
  }

  testWidgets('the date picker opens with English text', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('pcm'),
        supportedLocales: const [Locale('pcm')],
        localizationsDelegates: const [
          EnglishMaterialLocalizationsDelegate(),
          EnglishCupertinoLocalizationsDelegate(),
          EnglishWidgetsLocalizationsDelegate(),
        ],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDatePicker(
              context: context,
              initialDate: DateTime(2026, 12, 21),
              firstDate: DateTime(2026),
              lastDate: DateTime(2027),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Select date'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });
}
