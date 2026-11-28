import 'dart:ui';

import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => appLocaleOverride = null);

  test('the chosen language drives the text, and untranslated text falls back to English', () {
    appLocaleOverride = const Locale('pcm');
    expect(tr.tryAgain, 'Try am again');
    expect(tr.sendFundsTitle, 'Send money');
    appLocaleOverride = const Locale('yo');
    expect(tr.home, 'Ilé');
    expect(tr.trustFeesDeadlines, 'Fees & deadlines', reason: 'not translated yet, so English');
    appLocaleOverride = const Locale('en');
    expect(tr.tryAgain, 'Try again');
  });
}
