import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/policies/policy_screens.dart';
import 'package:cleer_core/data/policies.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

/// Legal-Terms and Legal-Privacy: the Terms of Service and Privacy Policy pages.
void main() {
  test('counsel has not signed off yet, so both pages are placeholders with six sections', () {
    for (final k in ['tos', 'privacy']) {
      expect(legalTexts[k], isNotNull, reason: k);
      expect(legalTexts[k]!.isFinal, isFalse, reason: k);
    }
    expect(legalSectionCount, 6);
    expect(const LegalText(sections: ['a'], updated: '1 Jan 2027').isFinal, isTrue);
    expect(const LegalText(sections: ['a']).isFinal, isFalse);
  });

  testWidgets('Terms of Service: notice, In short, six numbered sections, plain guide', (tester) async {
    await pumpScreen(tester, const PolicyReaderScreen(docKey: 'tos'), size: const Size(390, 1400));
    expect(find.text(tr.legalTermsTitle), findsOneWidget);
    expect(find.byKey(const Key('legal-placeholder')), findsOneWidget);
    expect(find.text(tr.legalPlaceholderNote), findsOneWidget);
    expect(find.text(tr.legalInShort), findsOneWidget);
    for (final t in [tr.legalTermsShort1, tr.legalTermsShort2, tr.legalTermsShort3, tr.legalTermsShort4]) {
      expect(find.text(t), findsOneWidget);
    }
    for (final t in [tr.legalTerms1, tr.legalTerms2, tr.legalTerms3, tr.legalTerms4, tr.legalTerms5, tr.legalTerms6]) {
      expect(find.text(t), findsOneWidget);
    }
    expect(find.text(tr.legalTextToFollow), findsNWidgets(6));
    // No date until counsel's wording is in.
    expect(find.textContaining('Last updated'), findsNothing);

    // The plain-English guide is still one tap away.
    await tester.tap(find.byKey(const Key('legal-plain-guide')));
    await settle(tester);
    expect(find.text(policies['tos']!.title), findsOneWidget);
    expect(find.text(policies['tos']!.sections.first.heading), findsOneWidget);
  });

  testWidgets('Privacy Policy: its own summary and sections', (tester) async {
    await pumpScreen(tester, const PolicyReaderScreen(docKey: 'privacy'), size: const Size(390, 1400));
    expect(find.text(tr.legalPrivacyTitle), findsOneWidget);
    for (final t in [tr.legalPrivacyShort1, tr.legalPrivacyShort2, tr.legalPrivacyShort3, tr.legalPrivacyShort4]) {
      expect(find.text(t), findsOneWidget);
    }
    for (final t in [tr.legalPrivacy1, tr.legalPrivacy2, tr.legalPrivacy3, tr.legalPrivacy4, tr.legalPrivacy5, tr.legalPrivacy6]) {
      expect(find.text(t), findsOneWidget);
    }
    expect(find.text(tr.legalTermsShort1), findsNothing);
  });

  testWidgets('once counsel signs off, the wording and date show and the notice goes', (tester) async {
    // Sample of how the page reads with final text: sections are counsel's, not ours.
    await pumpScreen(tester, const _Final(), size: const Size(390, 1400));
    expect(find.byKey(const Key('legal-placeholder')), findsNothing);
    expect(find.text(tr.legalTextToFollow), findsNothing);
    expect(find.text('Section one text.'), findsOneWidget);
    expect(find.text(tr.legalLastUpdated('1 Jan 2027')), findsOneWidget);
  });

  testWidgets('other policies still open the plain-English reader', (tester) async {
    await pumpScreen(tester, const PolicyReaderScreen(docKey: 'fees'));
    expect(find.byKey(const Key('legal-in-short')), findsNothing);
    expect(find.text(policies['fees']!.title), findsOneWidget);
  });
}

/// LegalDocScreen reads [legalTexts]; this sample shows the final layout through a local copy.
class _Final extends StatelessWidget {
  const _Final();
  @override
  Widget build(BuildContext context) => const LegalDocScreen(docKey: 'tos', text: LegalText(sections: ['Section one text.', 'Two.', 'Three.', 'Four.', 'Five.', 'Six.'], updated: '1 Jan 2027'));
}
