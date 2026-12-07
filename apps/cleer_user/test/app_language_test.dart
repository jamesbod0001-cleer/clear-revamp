import 'dart:ui';

import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => appLocaleOverride = null);

  test('the chosen language drives the text, and untranslated text falls back to English', () async {
    for (final code in ['pcm', 'yo']) {
      await loadTr(Locale(code));
    }
    appLocaleOverride = const Locale('pcm');
    expect(tr.tryAgain, 'Try am again');
    expect(tr.sendFundsTitle, 'Pay person');
    appLocaleOverride = const Locale('yo');
    expect(tr.home, 'Ilé');
    // Pidgin has only a few hundred strings, so most text falls back to English.
    appLocaleOverride = const Locale('pcm');
    expect(tr.trustFeesDeadlines, 'Fees & deadlines', reason: 'not translated yet, so English');
    appLocaleOverride = const Locale('en');
    expect(tr.tryAgain, 'Try again');
  });
}
