import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Kept apart from widget tests: fetching a language needs real time, which a widget test's clock does not give it.
void main() {
  test('the delivery wording exists in every language the app offers, not as English fallback', () async {
    final english = (tr.deliveryHowTitle, tr.topUpTitle, tr.deliverySeePrices, tr.shipPayFromPayoutTitle, tr.deliveryStreet);
    addTearDown(() => appLocaleOverride = null);
    for (final (code, _) in appLanguages.where((l) => l.$1 != 'en')) {
      await loadTr(Locale(code)); // languages other than English are fetched on first use
      appLocaleOverride = Locale(code);
      final here = (tr.deliveryHowTitle, tr.topUpTitle, tr.deliverySeePrices, tr.shipPayFromPayoutTitle, tr.deliveryStreet);
      // Pidgin keeps a few English words ("Street and area"); each language must still differ from English overall.
      expect(here == english, isFalse, reason: code);
      expect(tr.topUpAskBuyer('₦500'), contains('₦500'), reason: code);
    }
  });
}
