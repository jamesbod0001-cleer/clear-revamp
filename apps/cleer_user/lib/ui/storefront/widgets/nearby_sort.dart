import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';

/// How the Cleer sellers in a nearby search are ordered. Best deal keeps the server's order (exact matches, trust and
/// distance together); the others reorder the same results on the phone.
enum NearbySort { best, cheapest, closest, topRated }

String nearbySortLabel(NearbySort s) => switch (s) {
      NearbySort.best => tr.buyNearbySortBest,
      NearbySort.cheapest => tr.buyNearbySortCheapest,
      NearbySort.closest => tr.buyNearbySortClosest,
      NearbySort.topRated => tr.buyNearbySortTopRated,
    };

num? _price(Map<String, dynamic> s) {
  final ends = DateTime.tryParse(s['saleEndsAt']?.toString() ?? '');
  final sale = s['salePrice'] is num && (ends?.isAfter(DateTime.now()) ?? false);
  return (sale ? s['salePrice'] : s['price']) as num?;
}

/// The results in the chosen order. A result missing the figure a sort needs goes last, in the server's order.
List<Map<String, dynamic>> sortNearby(List<Map<String, dynamic>> results, NearbySort sort) {
  if (sort == NearbySort.best) return results;
  int byMissingLast(num? a, num? b, {bool descending = false}) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return descending ? b.compareTo(a) : a.compareTo(b);
  }

  final indexed = [for (var i = 0; i < results.length; i++) (i, results[i])];
  indexed.sort((x, y) {
    final a = x.$2, b = y.$2;
    final c = switch (sort) {
      NearbySort.cheapest => byMissingLast(_price(a), _price(b)),
      NearbySort.closest => byMissingLast(a['distanceKm'] as num?, b['distanceKm'] as num?),
      // Rating first, then the number of finished deals behind it.
      NearbySort.topRated => switch (byMissingLast(a['rating'] as num?, b['rating'] as num?, descending: true)) {
          0 => byMissingLast(a['completed'] as num?, b['completed'] as num?, descending: true),
          final r => r,
        },
      NearbySort.best => 0,
    };
    return c != 0 ? c : x.$1.compareTo(y.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// The four sort chips over the Cleer results.
class NearbySortChips extends StatelessWidget {
  const NearbySortChips({super.key, required this.value, required this.onChanged});
  final NearbySort value;
  final ValueChanged<NearbySort> onChanged;

  @override
  Widget build(BuildContext context) => KitChips(children: [
        for (final s in NearbySort.values) KitChip(key: Key('nearby-sort-${s.name}'), label: nearbySortLabel(s), selected: value == s, onTap: () => onChanged(s)),
      ]);
}
