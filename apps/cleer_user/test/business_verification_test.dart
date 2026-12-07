import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/kyb/widgets/business_verification_screen.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cleer/ui/kyc/widgets/verify_identity_screen.dart';

import 'screenshots/harness.dart';
import 'screenshots/kyc_test.dart' show signedInOverrides;

void main() {
  tearDown(() => appLocaleOverride = null);

  test('the role sent to the server is the same in every language; only the label is translated', () async {
    for (final code in ['en', 'pcm', 'ig', 'ha', 'yo']) {
      await loadTr(Locale(code));
      appLocaleOverride = Locale(code);
      expect(businessRoleKeys('BN'), ['proprietor', 'partner'], reason: code);
      expect(businessRoleKeys('RC'), ['director', 'shareholder'], reason: code);
    }
    appLocaleOverride = const Locale('ig');
    expect(businessRoleLabel('proprietor'), isNot('Proprietor'));
    appLocaleOverride = null;
    expect(businessRoleLabel('proprietor'), 'Proprietor');
  });

  test('a lookup that did not check the people on record does not say the name was not found', () {
    final lookup = BusinessLookup.fromJson({'found': true, 'registeredName': 'TUNDE GADGETS', 'registryStatus': 'ACTIVE'});
    expect(lookup.nameOnRecord, isNull);
    expect(BusinessLookup.fromJson({'found': true, 'nameOnRecord': false}).nameOnRecord, isFalse);
  });

  testWidgets('an account at the top limit is offered support rather than only "Not now"', (tester) async {
    const top = AccountLimit(tier: KycTier.business, limit: 20000000, used: 20000000, remaining: 0);
    await pumpScreen(tester, const Scaffold(body: LimitReachedSheet(limit: top, amount: 5000)));
    expect(find.text('Account limit reached'), findsOneWidget);
    expect(find.text('Contact support'), findsOneWidget);
  });

  testWidgets('"This isn’t me" after the ID is verified offers a report, not a futile re-entry', (tester) async {
    await pumpScreen(
        tester,
        const VerifyIdentityScreen(
            signup: true,
            initialResult: IdentityResult(status: IdentityStatus.verified, legalFirstName: 'Tunde', legalLastName: 'Bakare', attemptsLeft: 2)),
        overrides: signedInOverrides);
    await tester.tap(find.text('This isn’t me'));
    await settle(tester);
    expect(find.text('Report a problem'), findsOneWidget);
    expect(find.textContaining('Re-enter'), findsNothing);
    expect(find.textContaining('attempts left'), findsNothing);
    expect(find.textContaining('is now verified on your account'), findsOneWidget);
  });
}
