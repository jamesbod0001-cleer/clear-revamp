import 'package:cleer/ui/storefront/widgets/nearby_sort.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final results = <Map<String, dynamic>>[
    {'id': 'a', 'price': 90000, 'distanceKm': 6, 'rating': 4.5, 'completed': 30},
    {'id': 'b', 'price': 82000, 'distanceKm': 2, 'rating': 4.9, 'completed': 14},
    {'id': 'c', 'price': 95000, 'salePrice': 80000, 'saleEndsAt': DateTime.now().add(const Duration(days: 1)).toIso8601String(), 'rating': 4.9, 'completed': 40},
    {'id': 'd', 'distanceKm': 1},
  ];
  List<String> ids(NearbySort s) => [for (final r in sortNearby(results, s)) r['id'] as String];

  test('best deal keeps the server’s order; the others reorder, with missing figures last', () {
    expect(ids(NearbySort.best), ['a', 'b', 'c', 'd']);
    expect(ids(NearbySort.cheapest), ['c', 'b', 'a', 'd'], reason: 'a sale price that is still running counts');
    expect(ids(NearbySort.closest), ['d', 'b', 'a', 'c']);
    expect(ids(NearbySort.topRated), ['c', 'b', 'a', 'd'], reason: 'same rating: more finished deals first');
  });

  test('an ended sale uses the normal price', () {
    final ended = [
      {'id': 'x', 'price': 95000, 'salePrice': 10, 'saleEndsAt': DateTime.now().subtract(const Duration(days: 1)).toIso8601String()},
      {'id': 'y', 'price': 90000},
    ];
    expect([for (final r in sortNearby(ended, NearbySort.cheapest)) r['id']], ['y', 'x']);
  });
}
