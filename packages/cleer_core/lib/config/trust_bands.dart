/// Trust Score bands: the word, colour and icon a score is shown with everywhere (Home pill, deal and seller cards,
/// the profile ring). Colour is never the only sign: every band also has its number, a word and an icon.
enum TrustBand { excellent, good, building, atRisk, newAccount }

abstract final class TrustBands {
  /// The lowest score in each band. Below [building] is "At risk". Mirror these if the server ever uses them.
  static const int excellent = 80;
  static const int good = 60;
  static const int building = 40;

  /// The band for [score]. No score, or an account with no finished deals, is "New account": no history is not bad
  /// history, so it is shown in grey, not red.
  static TrustBand of(num? score, {bool hasHistory = true}) {
    if (score == null || !hasHistory) return TrustBand.newAccount;
    if (score >= excellent) return TrustBand.excellent;
    if (score >= good) return TrustBand.good;
    if (score >= building) return TrustBand.building;
    return TrustBand.atRisk;
  }

  /// The scores a band covers, as (from, to). Null for "New account".
  static (int, int)? range(TrustBand b) => switch (b) {
        TrustBand.excellent => (excellent, 100),
        TrustBand.good => (good, excellent - 1),
        TrustBand.building => (building, good - 1),
        TrustBand.atRisk => (0, building - 1),
        TrustBand.newAccount => null,
      };

  /// The next band up, for "How to get back to …". Null at the top and for a new account.
  static TrustBand? above(TrustBand b) => switch (b) {
        TrustBand.good => TrustBand.excellent,
        TrustBand.building => TrustBand.good,
        TrustBand.atRisk => TrustBand.building,
        _ => null,
      };

  /// Lower bands rank higher here, so a drop is `rank(now) > rank(before)`.
  static int rank(TrustBand b) => b.index;
}

/// How the score moved over a period, from the score now and the score history (newest first or any order).
class TrustMove {
  const TrustMove({required this.now, required this.before, required this.delta});
  final int now;
  final int before;
  final int delta;
  TrustBand get band => TrustBands.of(now);
  TrustBand get bandBefore => TrustBands.of(before);
  bool get droppedBand => TrustBands.rank(band) > TrustBands.rank(bandBefore);

  /// [changes] are (when, points). The change is the sum of points since [since].
  static TrustMove since(int now, Iterable<(DateTime, int)> changes, DateTime since) {
    var delta = 0;
    for (final (at, points) in changes) {
      if (!at.isBefore(since)) delta += points;
    }
    return TrustMove(now: now, before: (now - delta).clamp(0, 100), delta: delta);
  }
}
