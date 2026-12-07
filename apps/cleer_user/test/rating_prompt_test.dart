// Uber-style ratings: a completed deal opens the rating card by itself once, and the other person's stars show on the deal.
import 'dart:async';

import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/agreement_details_screen.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_counterparty_sheet.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_prompt.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

class _Details extends AgreementDetails {
  _Details(this.value);
  final Agreement value;
  @override
  FutureOr<Agreement> build(String id) => value;
}

void main() {
  final released = SampleData.ongoingAgreements.first.copyWith(id: 'r1', status: AgreementStatus.released);

  Future<void> open(WidgetTester tester, RatePromptStore store) => pumpScreen(
        tester,
        AgreementDetailsScreen(agreementId: 'r1', initialAgreement: released),
        size: const Size(390, 2200),
        overrides: [
          ...guestOverrides,
          ratePromptStoreProvider.overrideWithValue(store),
          agreementDetailsProvider('r1').overrideWith(() => _Details(released)),
          completedDealRatingProvider('r1').overrideWith((ref) async => {'available': true}),
        ],
      );

  testWidgets('the rating card opens by itself the first time only, and can be skipped', (tester) async {
    final store = RatePromptStore.memory();
    await open(tester, store);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(RateCounterpartySheet), findsOneWidget);
    // The guest is the buyer here: no "Paid promptly" tag, and the finished deal reads in the past tense.
    expect(find.text(tr.dealRatingPaidPromptly), findsNothing);
    expect(find.textContaining(RegExp(r'^You paid ')), findsOneWidget);
    await snap(tester, 'rating_prompt');
    await tester.tap(find.text(tr.skip));
    await tester.pumpAndSettle();
    expect(find.byType(RateCounterpartySheet), findsNothing);
    // Opening the same deal again: no pop-up, the "Rate this deal" button stays.
    await open(tester, store);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(RateCounterpartySheet), findsNothing);
    expect(find.text(tr.rateCompletedDeal), findsOneWidget);
  });

  test('a deal is claimed for the pop-up once', () async {
    final store = RatePromptStore.memory();
    expect(await store.claim('x'), isTrue);
    expect(await store.claim('x'), isFalse);
    expect(await store.claim('y'), isTrue);
  });

  testWidgets('the other person’s star rating shows next to their Trust Score', (tester) async {
    final live = SampleData.ongoingAgreements.first.copyWith(id: 'r2', status: AgreementStatus.inProgress);
    await pumpScreen(tester, AgreementDetailsScreen(agreementId: 'r2', initialAgreement: live), size: const Size(390, 2200), overrides: [...guestOverrides, agreementDetailsProvider('r2').overrideWith(() => _Details(live))]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('counterparty-rating')), findsOneWidget);
    expect(find.text('4.8 (12)'), findsOneWidget);
    // Their record: a readable month, short labels that fit, green because the ID is checked and no disputes lost.
    await tester.tap(find.byKey(const ValueKey('counterparty-rating')));
    await tester.pumpAndSettle();
    expect(find.text(tr.recordSinceMonth('November 2025')), findsOneWidget);
    expect(find.textContaining('2025-11-02'), findsNothing);
    for (final label in [tr.recordDeals, tr.recordLost, tr.recordTrust, tr.bizCheckRating]) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('a seller rating the buyer can say they paid promptly', (tester) async {
    final sold = SampleData.ongoingAgreements.firstWhere((a) => a.recipient?.id == SampleData.guestUser.id).copyWith(id: 'r3', status: AgreementStatus.released);
    await pumpScreen(tester, Scaffold(body: RateCounterpartySheet(agreement: sold)), size: const Size(390, 900), overrides: [...guestOverrides]);
    await tester.pumpAndSettle();
    expect(find.text(tr.dealRatingPaidPromptly), findsOneWidget);
  });

  testWidgets('the other person’s initials come from the name on the deal, since their account record isn’t sent', (tester) async {
    final noRecord = released.copyWith(id: 'r4', recipient: null, recipientName: 'Ada Okafor');
    await pumpScreen(
      tester,
      AgreementDetailsScreen(agreementId: 'r4', initialAgreement: noRecord),
      size: const Size(390, 2200),
      overrides: [
        ...guestOverrides,
        ratePromptStoreProvider.overrideWithValue(RatePromptStore.memory()),
        agreementDetailsProvider('r4').overrideWith(() => _Details(noRecord)),
        completedDealRatingProvider('r4').overrideWith((ref) async => {'available': false}),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('AO'), findsOneWidget);
    expect(find.text(tr.youPaidName('Ada Okafor')), findsOneWidget);
  });
}
