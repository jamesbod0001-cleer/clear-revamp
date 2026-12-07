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
  // More Lagos areas
  ('Ikotun', 'Lagos', 6.5480, 3.2700), ('Iyana Ipaja', 'Lagos', 6.6090, 3.2870), ('Abule Egba', 'Lagos', 6.6480, 3.2990),
  ('Ojo', 'Lagos', 6.4580, 3.1580), ('Amuwo Odofin', 'Lagos', 6.4480, 3.2990), ('Isolo', 'Lagos', 6.5370, 3.3180),
  ('Ilupeju', 'Lagos', 6.5536, 3.3567), ('Ketu', 'Lagos', 6.5970, 3.3870), ('Ogudu', 'Lagos', 6.5750, 3.3900),
  ('Ebute Metta', 'Lagos', 6.4890, 3.3800), ('Ajegunle', 'Lagos', 6.4510, 3.3330), ('Okota', 'Lagos', 6.5080, 3.3170),
  ('Sangotedo', 'Lagos', 6.4640, 3.6410), ('Ibeju-Lekki', 'Lagos', 6.4370, 3.8940),
  // More Abuja areas
  ('Asokoro', 'FCT Abuja', 9.0480, 7.5250), ('Jabi', 'FCT Abuja', 9.0680, 7.4250), ('Utako', 'FCT Abuja', 9.0680, 7.4400),
  ('Apo', 'FCT Abuja', 8.9850, 7.4900), ('Nyanya', 'FCT Abuja', 9.0230, 7.5650), ('Gwagwalada', 'FCT Abuja', 8.9430, 7.0830),
  ('Bwari', 'FCT Abuja', 9.2800, 7.3800), ('Kuje', 'FCT Abuja', 8.8790, 7.2280),
  // State capitals that were missing
  ('Jalingo', 'Taraba', 8.8937, 11.3596), ('Damaturu', 'Yobe', 11.7470, 11.9608), ('Dutse', 'Jigawa', 11.7562, 9.3390),
  ('Birnin Kebbi', 'Kebbi', 12.4539, 4.1975), ('Gusau', 'Zamfara', 12.1628, 6.6614),
  // More towns, by state
  ('Ijebu Ode', 'Ogun', 6.8194, 3.9173), ('Sagamu', 'Ogun', 6.8485, 3.6463), ('Ifo', 'Ogun', 6.8150, 3.1950),
  ('Mowe', 'Ogun', 6.8070, 3.4370), ('Ilaro', 'Ogun', 6.8890, 3.0140), ('Agbara', 'Ogun', 6.5110, 3.1110),
  ('Oyo', 'Oyo', 7.8526, 3.9312), ('Iseyin', 'Oyo', 7.9700, 3.5910), ('Saki', 'Oyo', 8.6670, 3.3940),
  ('Ilesa', 'Osun', 7.6280, 4.7420), ('Ede', 'Osun', 7.7390, 4.4360), ('Iwo', 'Osun', 7.6350, 4.1810),
  ('Ondo', 'Ondo', 7.0930, 4.8350), ('Owo', 'Ondo', 7.1960, 5.5870), ('Okitipupa', 'Ondo', 6.5020, 4.7800),
  ('Ikare', 'Ondo', 7.5250, 5.7500), ('Ikere-Ekiti', 'Ekiti', 7.4980, 5.2310), ('Offa', 'Kwara', 8.1490, 4.7200),
  ('Auchi', 'Edo', 7.0670, 6.2630), ('Ekpoma', 'Edo', 6.7430, 6.1400), ('Uromi', 'Edo', 6.7000, 6.3330),
  ('Sapele', 'Delta', 5.8940, 5.6770), ('Ughelli', 'Delta', 5.4900, 6.0070), ('Agbor', 'Delta', 6.2540, 6.1940),
  ('Ekwulobia', 'Anambra', 6.0240, 7.0850), ('Ihiala', 'Anambra', 5.8540, 6.8600), ('Orlu', 'Imo', 5.7960, 7.0350),
  ('Okigwe', 'Imo', 5.8290, 7.3510), ('Ohafia', 'Abia', 5.6170, 7.8330), ('Nsukka', 'Enugu', 6.8570, 7.3960),
  ('Afikpo', 'Ebonyi', 5.8920, 7.9350), ('Eket', 'Akwa Ibom', 4.6420, 7.9240), ('Ikot Ekpene', 'Akwa Ibom', 5.1820, 7.7150),
  ('Oron', 'Akwa Ibom', 4.8240, 8.2330), ('Ikom', 'Cross River', 5.9670, 8.7060), ('Ogoja', 'Cross River', 6.6580, 8.7990),
  ('Bonny', 'Rivers', 4.4330, 7.1670), ('Omoku', 'Rivers', 5.3420, 6.6560), ('Gboko', 'Benue', 7.3250, 9.0050),
  ('Otukpo', 'Benue', 7.1900, 8.1300), ('Okene', 'Kogi', 7.5510, 6.2360), ('Anyigba', 'Kogi', 7.4930, 7.1740),
  ('Kabba', 'Kogi', 7.8280, 6.0730), ('Suleja', 'Niger', 9.1810, 7.1790), ('Bida', 'Niger', 9.0800, 6.0100),
  ('Kontagora', 'Niger', 10.4030, 5.4700), ('Bukuru', 'Plateau', 9.7950, 8.8670), ('Keffi', 'Nasarawa', 8.8470, 7.8740),
  ('Mararaba', 'Nasarawa', 9.0360, 7.6000), ('Akwanga', 'Nasarawa', 8.9100, 8.4080), ('Kafanchan', 'Kaduna', 9.5830, 8.2920),
  ('Funtua', 'Katsina', 11.5230, 7.3080), ('Daura', 'Katsina', 13.0330, 8.3180), ('Hadejia', 'Jigawa', 12.4500, 10.0400),
  ('Azare', 'Bauchi', 11.6760, 10.1950), ('Biu', 'Borno', 10.6110, 12.1950), ('Mubi', 'Adamawa', 10.2670, 13.2670),
  ('Numan', 'Adamawa', 9.4670, 12.0330), ('Wukari', 'Taraba', 7.8710, 9.7800), ('Potiskum', 'Yobe', 11.7090, 11.0810),
  ('Nguru', 'Yobe', 12.8790, 10.4530), ('Argungu', 'Kebbi', 12.7450, 4.5250), ('Kaura Namoda', 'Zamfara', 12.5940, 6.5860),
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

/// Places whose name or state contains [query]; names that start with it come first. Typing a state ("Kebbi",
/// "Rivers") lists every place we know in it, so the list is not cut short.
List<NgPlace> searchPlaces(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return [for (final n in _featured) _asPlace(_places.firstWhere((p) => p.$1 == n))];
  final hits = _places.where((p) => '${p.$1} ${p.$2}'.toLowerCase().contains(q)).toList()
    ..sort((a, b) => (a.$1.toLowerCase().startsWith(q) ? 0 : 1) - (b.$1.toLowerCase().startsWith(q) ? 0 : 1));
  return [for (final p in hits.take(40)) _asPlace(p)];
}

/// The place with exactly this name ("ikeja", "Port Harcourt"), for an area someone said out loud.
NgPlace? placeNamed(String name) {
  final q = name.trim().toLowerCase();
  for (final p in _places) {
    if (p.$1.toLowerCase() == q) return _asPlace(p);
  }
  return null;
}

/// The city or state a known area sits in ("Lagos" for Ikeja, "Abuja" for Wuse). Null when the place is not in the
/// list or is itself that city.
String? parentCity(String area) {
  final place = placeNamed(area);
  if (place == null) return null;
  final parent = place.state.replaceFirst(RegExp(r'^FCT\s+'), '');
  return parent.toLowerCase() == place.name.toLowerCase() ? null : parent;
}
