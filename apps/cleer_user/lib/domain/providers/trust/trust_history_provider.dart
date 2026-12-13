import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One change to the signed-in user's Trust Score, as recorded on the server.
class TrustChange {
  const TrustChange({required this.heading, required this.points, required this.scoreAfter, required this.createdAt});

  final String heading;
  final int points;
  final int scoreAfter;
  final DateTime createdAt;

  factory TrustChange.fromJson(Map<String, dynamic> m) => TrustChange(
        heading: m['heading'] as String? ?? '',
        points: (m['points'] as num?)?.toInt() ?? 0,
        scoreAfter: (m['scoreAfter'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.tryParse(m['createdAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      );
}

class TrustHistory {
  const TrustHistory({required this.score, required this.changes, this.rating, this.ratings = 0});

  /// Average stars others gave you (revealed ratings, one per person), and how many. Null with no ratings yet.
  final double? rating;
  final int ratings;

  /// The current Trust Score, or null if it can't be read. Never a stand-in number.
  final int? score;

  /// Newest first. The points add up to the current score.
  final List<TrustChange> changes;
}

/// growthAction 'trustHistory'. Guest mode has no account, so it shows no changes and no score.
final trustHistoryProvider = FutureProvider.autoDispose<TrustHistory>((ref) async {
  // Shown on Profile, which stays open behind the other tabs: the score moves when a deal completes or is rated.
  rereadOnChange(ref);
  if (ref.watch(guestModeProvider)) return const TrustHistory(score: null, changes: []);
  final r = Map<String, dynamic>.from(await runGrowth(ref.watch(growthRepositoryProvider), 'trustHistory'));
  final rows = (r['rows'] as List? ?? const []).map((e) => TrustChange.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  return TrustHistory(score: (r['score'] as num?)?.toInt(), changes: rows, rating: (r['rating'] as num?)?.toDouble(), ratings: (r['ratings'] as num?)?.toInt() ?? 0);
});
