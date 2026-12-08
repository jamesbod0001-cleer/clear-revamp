/// Web-Find: how a buyer orders Cleer sellers' results. Best deal keeps the server's order (match first, then the
/// lowest price); the others re-sort on what each result carries. A result missing the value goes last.
/// Soonest (Nearby-Service) sorts services by their next open time.
enum FindSort { best, cheapest, closest, soonest, topRated }

num? _price(Map<String, dynamic> s) {
  final ends = DateTime.tryParse(s['saleEndsAt']?.toString() ?? '');
  final sale = s['salePrice'];
  if (sale is num && (ends?.isAfter(DateTime.now()) ?? false)) return sale;
  return s['price'] as num?;
}

List<Map<String, dynamic>> sortFindResults(List<Map<String, dynamic>> results, FindSort by) {
  if (by == FindSort.best) return results;
  int cmp(num? a, num? b, {bool high = false}) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return high ? b.compareTo(a) : a.compareTo(b);
  }

  final indexed = results.indexed.toList();
  indexed.sort((x, y) {
    final a = x.$2, b = y.$2;
    final c = switch (by) {
      FindSort.cheapest => cmp(_price(a), _price(b)),
      FindSort.closest => cmp(a['distanceKm'] as num?, b['distanceKm'] as num?),
      FindSort.soonest => cmp(DateTime.tryParse('${a['startsAt'] ?? ''}')?.millisecondsSinceEpoch, DateTime.tryParse('${b['startsAt'] ?? ''}')?.millisecondsSinceEpoch),
      FindSort.topRated => cmp(a['rating'] as num?, b['rating'] as num?, high: true) != 0
          ? cmp(a['rating'] as num?, b['rating'] as num?, high: true)
          : cmp(a['completed'] as num?, b['completed'] as num?, high: true),
      FindSort.best => 0,
    };
    return c != 0 ? c : x.$1.compareTo(y.$1);
  });
  return [for (final (_, s) in indexed) s];
}
