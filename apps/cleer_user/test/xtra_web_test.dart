import 'package:cleer/domain/policies/find_sort.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final soon = DateTime.now().add(const Duration(days: 1)).toIso8601String();
  final past = DateTime.now().subtract(const Duration(days: 1)).toIso8601String();
  final results = <Map<String, dynamic>>[
    {'handle': 'halima', 'price': 82000, 'distanceKm': 2, 'rating': 4.9, 'completed': 14},
    {'handle': 'emeka', 'price': 85500, 'salePrice': 79000, 'saleEndsAt': soon, 'distanceKm': 6, 'rating': 4.7, 'completed': 31},
    {'handle': 'bisi', 'price': 87000, 'salePrice': 70000, 'saleEndsAt': past, 'distanceKm': 9, 'rating': 4.9, 'completed': 30},
    {'handle': 'musa', 'price': 80000, 'rating': 4.8, 'completed': 22},
  ];
  List<String> order(FindSort by) => [for (final s in sortFindResults(results, by)) s['handle'] as String];

  test('Best deal keeps the server’s order', () => expect(order(FindSort.best), ['halima', 'emeka', 'bisi', 'musa']));
  test('Cheapest counts a sale only while it runs', () => expect(order(FindSort.cheapest), ['emeka', 'musa', 'halima', 'bisi']));
  test('Closest puts results with no distance last', () => expect(order(FindSort.closest), ['halima', 'emeka', 'bisi', 'musa']));
  test('Top rated breaks ties on completed deals', () => expect(order(FindSort.topRated), ['bisi', 'halima', 'musa', 'emeka']));
}
