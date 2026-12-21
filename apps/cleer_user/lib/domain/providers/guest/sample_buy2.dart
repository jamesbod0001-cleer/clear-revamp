/// Preview ("Look around") records for the rest of the buyer journey: Find results for a product and a service,
/// a posted request with replies (Find-Ask), a job with quotes (Find-Quotes), a seller check (Trust-Verify), an
/// order to repeat (Back-2-Reorder) and the reminders list (Back-3). Nothing here is real.
abstract final class SampleBuy2 {
  static DateTime get _now => DateTime.now();

  /// The item the preview searches when the buyer presses Search with nothing typed.
  static const productQuery = 'Rice, 50kg bag';
  static const serviceQuery = 'Fix a leaking kitchen sink';

  /// Cleer sellers for a product search, in the server's shape (shared/nearby-storefronts.ts).
  static List<Map<String, dynamic>> products() => [
        {'handle': 'halima-foods', 'name': 'Halima Foods', 'city': 'Ikeja', 'product': '50kg bag of rice, long grain', 'listingId': 'pl-rice-1', 'match': 'exact',
          'price': 82000, 'stock': 12, 'rating': 4.9, 'completed': 14, 'distanceKm': 2, 'business': true,
          'category': 'physical_goods', 'delivery': ['RIDER', 'COURIER'], 'pickup': true, 'courierReady': true, 'ownDeliveryFee': 2500, 'ownDeliveryDays': 0},
        {'handle': 'emeka-wholesale', 'name': 'Emeka Wholesale', 'city': 'Ikeja', 'product': 'Rice, 50kg (long grain)', 'listingId': 'pl-rice-2', 'match': 'exact',
          'price': 85500, 'stock': 3, 'rating': 4.6, 'completed': 22, 'distanceKm': 6,
          'category': 'physical_goods', 'delivery': ['COURIER'], 'pickup': false, 'courierReady': true},
        {'handle': 'bisi-provisions', 'name': 'Bisi Provisions', 'city': 'Ogba', 'product': 'Rice, 50kg (Mama Gold)', 'listingId': 'pl-rice-3', 'match': 'exact',
          'price': 87000, 'stock': 30, 'rating': 4.8, 'completed': 9, 'distanceKm': 9,
          'category': 'physical_goods', 'delivery': <String>[], 'pickup': true, 'courierReady': false},
        {'handle': 'musa-grains', 'name': 'Musa Grains', 'city': 'Ikeja', 'product': 'Rice, 25kg × 2 bags', 'listingId': 'pl-rice-4', 'match': 'close',
          'price': 80000, 'stock': 8, 'rating': 4.5, 'completed': 31, 'distanceKm': 4,
          'category': 'physical_goods', 'delivery': ['RIDER'], 'pickup': false, 'courierReady': false, 'ownDeliveryFee': 2500, 'ownDeliveryDays': 0},
      ];

  /// Verified providers for a service search, with their next open time where they have one.
  static List<Map<String, dynamic>> services() => [
        {'handle': 'chidi-plumbing', 'name': 'Chidi Plumbing', 'city': 'Ikeja', 'product': 'Kitchen sink leak repair', 'listingId': 'pl-sink-1', 'match': 'exact',
          'price': 18000, 'rating': 4.8, 'completed': 31, 'distanceKm': 3, 'category': 'service_work', 'callOutFee': 0, 'partsIncluded': true, 'priceKind': 'FIXED',
          'startsAt': _now.add(const Duration(hours: 3)).toIso8601String()},
        {'handle': 'tola-fix-it', 'name': 'Tola Fix-It', 'city': 'Ikeja', 'product': 'Sink and tap repairs', 'listingId': 'pl-sink-2', 'match': 'exact',
          'price': 20000, 'rating': 4.6, 'completed': 12, 'distanceKm': 5, 'category': 'service_work', 'priceKind': 'FIXED',
          'startsAt': DateTime(_now.year, _now.month, _now.day + 1, 9).toIso8601String()},
        {'handle': 'kunle-works', 'name': 'Kunle Works', 'city': 'Ikeja', 'product': 'General plumbing', 'listingId': 'pl-sink-3', 'match': 'exact',
          'price': 15000, 'rating': 4.4, 'completed': 7, 'distanceKm': 2, 'category': 'service_work', 'priceKind': 'QUOTE'},
      ];

  /// A posted request for rice (2 of 6 shops replied) and a job with 2 of 5 quotes, in requestView's shape.
  static List<Map<String, dynamic>> requests() => [
        {
          'id': 'req-rice', 'item': productQuery, 'area': 'Ikeja', 'status': 'OPEN', 'openedAt': _now.subtract(const Duration(hours: 2)).toIso8601String(),
          'shops': const [], 'wanted': true, 'budget': 90000, 'sellersTold': 6, 'kind': 'PRODUCT', 'spec': {'type': 'Long grain · any brand'},
          'offers': [
            {'id': 'o1', 'storeName': 'Halima Foods', 'handle': 'halima-foods', 'price': 86500, 'state': 'OPEN', 'sellerVerified': true,
              'sellerCompleted': 14, 'sellerTrust': 86, 'shopCity': 'Ikeja', 'pickup': true, 'courier': true},
            {'id': 'o2', 'storeName': 'Mama Tee Stores', 'handle': 'mama-tee', 'price': 88000, 'state': 'OPEN', 'sellerVerified': true,
              'sellerCompleted': 6, 'sellerTrust': 74, 'shopCity': 'Ikeja', 'pickup': true, 'courier': false},
          ],
        },
        {
          'id': 'req-sink', 'item': serviceQuery, 'area': 'Ikeja', 'status': 'OPEN', 'openedAt': _now.subtract(const Duration(hours: 1)).toIso8601String(),
          'shops': const [], 'wanted': true, 'budget': 25000, 'sellersTold': 5, 'kind': 'SERVICE', 'spec': {'includes': 'PARTS_AND_LABOUR', 'when': 'SOON'},
          'offers': [
            {'id': 'q1', 'storeName': 'Tayo Plumbing', 'handle': 'tayo-plumbing', 'price': 18000, 'state': 'OPEN', 'sellerVerified': true,
              'sellerCompleted': 40, 'sellerTrust': 81, 'shopCity': 'Ikeja', 'when': 'Today, 4:00 PM'},
            {'id': 'q2', 'storeName': 'FixRight Ikeja', 'handle': 'fixright', 'price': 21500, 'state': 'OPEN', 'sellerVerified': true,
              'sellerCompleted': 11, 'sellerTrust': 69, 'shopCity': 'Ikeja', 'when': 'Tomorrow morning'},
          ],
        },
      ];

  /// Trust-Verify: what a check of a real Cleer seller's link returns (shared/scam-shield.ts scamCheck).
  static const sellerLink = 'bimbos-bakes';
  static Map<String, dynamic> sellerCheck() => {
        'kind': 'clean', 'title': 'No reports found', 'body': 'ID verified with completed deals on Cleer. Still pay only through Cleer.',
        'rows': const [], 'subject': 'HANDLE',
        'seller': {'handle': 'bimbos-bakes', 'name': 'Bimbo’s Bakes', 'trust': 88, 'verified': true, 'business': true},
      };

  /// Back-2-Reorder: the guest's last rice order and the listing as it is today (growth action reorderInfo).
  static Map<String, dynamic> reorder() => {
        'reorderable': true, 'listingId': 'pl-rice-1', 'handle': 'halima-foods', 'storeName': 'Halima Foods', 'trust': 91,
        'title': 'Rice, 50kg bag, long grain', 'lastPrice': 82000, 'lastAt': _now.subtract(const Duration(days: 30)).toIso8601String(),
        'price': 84000, 'available': true, 'delivery': ['RIDER', 'COURIER'], 'pickup': true, 'courierReady': true,
      };

  /// Back-1-Home "Buy again": three finished shop orders the guest could order again (growth action buyAgain).
  static List<Map<String, dynamic>> buyAgain() => [
        {'agreementId': 'again-cut', 'reorderable': true, 'available': true, 'listingId': 'pl-cut-1', 'handle': 'sunny-cuts', 'storeName': 'Sunny Cuts',
          'title': 'Fade', 'category': 'service_work', 'price': 3000, 'lastPrice': 3000, 'lastAt': _now.subtract(const Duration(days: 21)).toIso8601String()},
        {'agreementId': 'again-cake', 'reorderable': true, 'available': true, 'listingId': 'pl-cake-1', 'handle': 'bimbos-bakes', 'storeName': 'Bimbo’s Bakes',
          'title': 'Red velvet, 3 tiers', 'category': 'physical_goods', 'price': 45000, 'lastPrice': 45000, 'lastAt': _now.subtract(const Duration(days: 60)).toIso8601String()},
        {'agreementId': 'again-rice', ...reorder(), 'title': 'Rice, 50kg', 'category': 'physical_goods', 'price': 82000},
      ];

  /// Back-3-Reminders: suggestions the preview shows. Signed-in buyers get theirs from growth action reminderSuggestions.
  static List<({String title, String sub, String tag})> suggestions() => const [
        (title: 'Amaka’s birthday', sub: 'You ordered her cake from Bimbo last year', tag: 'In 2 weeks'),
        (title: 'Haircut at Sunny Cuts', sub: 'You usually go every 3 weeks', tag: 'This week'),
      ];

  /// Back-3-Reminders, "If you sell": a listing running low and buyers looking near the shop.
  static const lowStock = (title: 'Rice, 50kg bag', stock: 3);
  static const wantedNearYou = 2;
}
