import 'dart:math' as math;

/// Well-known Nigerian areas and cities with approximate centres, for naming where a buyer is
/// ("Ikeja, Lagos") without sending their location anywhere. Coordinates are approximate on purpose.
const _places = <(String, String, double, double)>[
  // The two biggest cities by name, for someone who just types "Lagos" or "Abuja"; their areas follow and win when closer.
  ('Lagos', 'Lagos', 6.5244, 3.3792), ('Abuja', 'FCT Abuja', 9.0579, 7.4951),
  // Lagos areas
  ('Ikeja', 'Lagos', 6.6018, 3.3515), ('Yaba', 'Lagos', 6.5095, 3.3711), ('Surulere', 'Lagos', 6.5000, 3.3500),
  ('Lekki', 'Lagos', 6.4478, 3.4723), ('Ajah', 'Lagos', 6.4670, 3.6010), ('Victoria Island', 'Lagos', 6.4281, 3.4219),
  ('Ikoyi', 'Lagos', 6.4549, 3.4246), ('Lagos Island', 'Lagos', 6.4541, 3.3947), ('Apapa', 'Lagos', 6.4489, 3.3590),
  ('Oshodi', 'Lagos', 6.5553, 3.3433), ('Mushin', 'Lagos', 6.5273, 3.3541), ('Agege', 'Lagos', 6.6180, 3.3209),
  ('Ogba', 'Lagos', 6.6260, 3.3410), ('Maryland', 'Lagos', 6.5720, 3.3660), ('Gbagada', 'Lagos', 6.5568, 3.3915),
  ('Ojota', 'Lagos', 6.5878, 3.3789), ('Magodo', 'Lagos', 6.6170, 3.3830), ('Egbeda', 'Lagos', 6.5920, 3.2930),
  ('Festac', 'Lagos', 6.4664, 3.2835), ('Ikorodu', 'Lagos', 6.6194, 3.5105), ('Badagry', 'Lagos', 6.4316, 2.8876),
  ('Epe', 'Lagos', 6.5841, 3.9836),
  // Abuja areas
  ('Wuse', 'FCT Abuja', 9.0764, 7.4698), ('Garki', 'FCT Abuja', 9.0347, 7.4878), ('Maitama', 'FCT Abuja', 9.0882, 7.4934),
  ('Gwarinpa', 'FCT Abuja', 9.1099, 7.4042), ('Kubwa', 'FCT Abuja', 9.1550, 7.3220), ('Lugbe', 'FCT Abuja', 8.9740, 7.3670),
  // Cities
  ('Port Harcourt', 'Rivers', 4.8156, 7.0498), ('Ibadan', 'Oyo', 7.3775, 3.9470), ('Kano', 'Kano', 12.0022, 8.5920),
  ('Kaduna', 'Kaduna', 10.5105, 7.4165), ('Benin City', 'Edo', 6.3350, 5.6037), ('Enugu', 'Enugu', 6.4584, 7.5464),
  ('Abeokuta', 'Ogun', 7.1475, 3.3619), ('Sango Ota', 'Ogun', 6.6920, 3.2320), ('Ilorin', 'Kwara', 8.4966, 4.5421),
  ('Jos', 'Plateau', 9.8965, 8.8583), ('Warri', 'Delta', 5.5167, 5.7500), ('Asaba', 'Delta', 6.1982, 6.7349),
  ('Onitsha', 'Anambra', 6.1498, 6.7857), ('Awka', 'Anambra', 6.2104, 7.0741), ('Nnewi', 'Anambra', 6.0100, 6.9100),
  ('Aba', 'Abia', 5.1066, 7.3667), ('Umuahia', 'Abia', 5.5250, 7.4944), ('Owerri', 'Imo', 5.4836, 7.0333),
  ('Uyo', 'Akwa Ibom', 5.0377, 7.9128), ('Calabar', 'Cross River', 4.9757, 8.3417), ('Akure', 'Ondo', 7.2571, 5.2058),
  ('Osogbo', 'Osun', 7.7827, 4.5418), ('Ile-Ife', 'Osun', 7.4905, 4.5521), ('Ado-Ekiti', 'Ekiti', 7.6211, 5.2215),
  ('Ogbomosho', 'Oyo', 8.1335, 4.2407), ('Maiduguri', 'Borno', 11.8333, 13.1500), ('Sokoto', 'Sokoto', 13.0059, 5.2476),
  ('Makurdi', 'Benue', 7.7322, 8.5391), ('Minna', 'Niger', 9.6139, 6.5569), ('Lokoja', 'Kogi', 7.8023, 6.7333),
  ('Yola', 'Adamawa', 9.2035, 12.4954), ('Bauchi', 'Bauchi', 10.3158, 9.8442), ('Zaria', 'Kaduna', 11.0855, 7.7199),
  ('Abakaliki', 'Ebonyi', 6.3249, 8.1137), ('Yenagoa', 'Bayelsa', 4.9267, 6.2676), ('Lafia', 'Nasarawa', 8.4939, 8.5153),
  ('Gombe', 'Gombe', 10.2897, 11.1673), ('Katsina', 'Katsina', 12.9908, 7.6018),
];

double _km(double lat1, double lng1, double lat2, double lng2) {
  const rad = math.pi / 180;
  final a = math.pow(math.sin((lat2 - lat1) * rad / 2), 2) + math.cos(lat1 * rad) * math.cos(lat2 * rad) * math.pow(math.sin((lng2 - lng1) * rad / 2), 2);
  return 12742 * math.asin(math.sqrt(math.min(1, a.toDouble())));
}

/// The nearest known place within 40 km, as (label for the chip, city or area to search by). Null when none is close.
({String label, String area})? nearestPlace(double latitude, double longitude) {
  (String, String, double, double)? best;
  var bestKm = 40.0;
  for (final p in _places) {
    final d = _km(latitude, longitude, p.$3, p.$4);
    if (d < bestKm) {
      bestKm = d;
      best = p;
    }
  }
  if (best == null) return null;
  return (label: best.$1 == best.$2 ? best.$1 : '${best.$1}, ${best.$2}', area: best.$1);
}

/// A place a buyer can pick to search around.
typedef NgPlace = ({String name, String state, String label, double latitude, double longitude});

NgPlace _asPlace((String, String, double, double) p) =>
    (name: p.$1, state: p.$2, label: p.$1 == p.$2 ? p.$1 : '${p.$1}, ${p.$2}', latitude: p.$3, longitude: p.$4);

/// Shown first when nothing is typed, in the prototype's order.
const _featured = ['Ikeja', 'Lekki', 'Yaba', 'Surulere', 'Wuse', 'Garki', 'Port Harcourt', 'Ibadan', 'Kano', 'Enugu', 'Benin City', 'Kaduna'];

/// Up to twelve places whose name or state contains [query]; names that start with it come first.
List<NgPlace> searchPlaces(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return [for (final n in _featured) _asPlace(_places.firstWhere((p) => p.$1 == n))];
  final hits = _places.where((p) => '${p.$1} ${p.$2}'.toLowerCase().contains(q)).toList()
    ..sort((a, b) => (a.$1.toLowerCase().startsWith(q) ? 0 : 1) - (b.$1.toLowerCase().startsWith(q) ? 0 : 1));
  return [for (final p in hits.take(12)) _asPlace(p)];
}

/// The place with exactly this name ("ikeja", "Port Harcourt"), for an area someone said out loud.
NgPlace? placeNamed(String name) {
  final q = name.trim().toLowerCase();
  for (final p in _places) {
    if (p.$1.toLowerCase() == q) return _asPlace(p);
  }
  return null;
}
