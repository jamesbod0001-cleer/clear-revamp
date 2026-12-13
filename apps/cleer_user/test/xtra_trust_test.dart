import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/trust/trust_history_provider.dart';
import 'package:cleer/ui/trust/score_history_screen.dart';
import 'package:cleer/ui/trust/trust_band_ui.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

class _Growth extends Fake implements GrowthRepository {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return Success({'ok': true});
  }
}

void main() {
  testWidgets('the pill says the band in words and shows a new account in grey', (tester) async {
    await pumpScreen(tester, const Scaffold(body: Column(children: [TrustBandPill(score: 82), TrustBandPill(score: 51), TrustBandPill(score: 27), TrustBandPill(score: 12, hasHistory: false)])));
    expect(find.text('Trust 82 · Excellent'), findsOneWidget);
    expect(find.text('Trust 51 · Building'), findsOneWidget);
    expect(find.text('Trust 27 · At risk'), findsOneWidget);
    expect(find.text('New account'), findsOneWidget);
    expect(find.byKey(const ValueKey('trust-band-newAccount')), findsOneWidget);
  });

  testWidgets('in preview a score that left Excellent shows the drop, the way back and the bands', (tester) async {
    await pumpScreen(tester, const ScoreHistoryScreen(), overrides: [guestModeProvider.overrideWith(_GuestOn.new)], size: const Size(390, 2400));
    expect(find.byKey(const ValueKey('trust-score-number')), findsOneWidget);
    expect(find.text('Good'), findsWidgets);
    expect(find.text('▼ 8 this week · was Excellent'), findsOneWidget);
    expect(find.text('How to get back to Excellent'), findsOneWidget);
    expect(find.text('Excellent · 80–100'), findsOneWidget);
    expect(find.text('At risk · 0–39'), findsOneWidget);
    // Trust-Colours: what each band means, as the board says it and as the rules behind it do.
    for (final t in [
      'Top of search. Higher limits. Buyers see a green seal.',
      'New, or recovering. Smaller deals while you build history.',
      'Recent lost disputes or cancellations. Cleer checks your pay codes first, and buyers see a warning before they pay you.',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Ask for a review'), findsOneWidget);
  });

  testWidgets('a signed-in user asks for a review with a note', (tester) async {
    final growth = _Growth();
    await pumpScreen(tester, const ScoreHistoryScreen(), size: const Size(390, 2400), overrides: [
      trustHistoryProvider.overrideWith((ref) async => TrustHistory(score: 55, changes: [
            TrustChange(heading: 'Lost a dispute', points: -10, scoreAfter: 55, createdAt: DateTime.now().subtract(const Duration(days: 1))),
          ])),
      growthRepositoryProvider.overrideWithValue(growth),
    ]);
    expect(find.text('▼ 10 this week · was Good'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trust-ask-review')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('trust-review-note')), 'The buyer withdrew the dispute');
    await tester.tap(find.byKey(const ValueKey('trust-review-send')));
    await tester.pumpAndSettle();
    expect(growth.calls.single.$1, 'trustReviewRequest');
    expect(growth.calls.single.$2['note'], 'The buyer withdrew the dispute');
    expect(find.text('Sent. A person will reply in your support chat.'), findsOneWidget);
  });

  test('bands follow the rules', () {
    expect(TrustBands.of(TrustBands.excellent), TrustBand.excellent);
    expect(TrustBands.of(TrustBands.building - 1), TrustBand.atRisk);
  });
}
