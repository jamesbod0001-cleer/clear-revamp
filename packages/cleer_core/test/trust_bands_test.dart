import 'package:cleer_core/config/trust_bands.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('scores fall into the four bands at 80, 60 and 40', () {
    expect(TrustBands.of(100), TrustBand.excellent);
    expect(TrustBands.of(80), TrustBand.excellent);
    expect(TrustBands.of(79), TrustBand.good);
    expect(TrustBands.of(60), TrustBand.good);
    expect(TrustBands.of(59), TrustBand.building);
    expect(TrustBands.of(40), TrustBand.building);
    expect(TrustBands.of(39), TrustBand.atRisk);
    expect(TrustBands.of(0), TrustBand.atRisk);
  });

  test('no score or no history is a new account, never at risk', () {
    expect(TrustBands.of(null), TrustBand.newAccount);
    expect(TrustBands.of(20, hasHistory: false), TrustBand.newAccount);
    expect(TrustBands.range(TrustBand.newAccount), isNull);
    expect(TrustBands.range(TrustBand.good), (60, 79));
  });

  test('a week’s changes show the score before and whether it left its band', () {
    final now = DateTime(2026, 12, 8);
    final change = TrustMove.since(74, [(DateTime(2026, 12, 3), -6), (DateTime(2026, 12, 5), -2), (DateTime(2026, 11, 20), 4)], now.subtract(const Duration(days: 7)));
    expect(change.delta, -8);
    expect(change.before, 82);
    expect(change.bandBefore, TrustBand.excellent);
    expect(change.band, TrustBand.good);
    expect(change.droppedBand, isTrue);
    expect(TrustBands.above(TrustBand.good), TrustBand.excellent);
    expect(TrustBands.above(TrustBand.excellent), isNull);
  });
}
