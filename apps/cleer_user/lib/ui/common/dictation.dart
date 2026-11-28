final _filler = RegExp(
  r"^(?:(?:abeg|i\s+beg|please)[,\s]+)?(?:i\s+(?:dey|de)\s+find|i\s+(?:dey|de)\s+look\s+for|i\s+want(?:\s+to)?\s+buy|i\s+need|i'?m\s+looking\s+for|i\s+am\s+looking\s+for|looking\s+for|find\s+me|where\s+i\s+fit\s+(?:buy|get))\s+",
  caseSensitive: false,
);
final _place = RegExp(r"^(.+?)\s+(?:in|for|for inside|inside|around|near|for around|at)\s+([A-Za-z][A-Za-z .'-]{1,40})$", caseSensitive: false);

/// Same rule as the backend's splitSpokenSearch: "I dey find iPhone 13 for Ikeja" → ("iPhone 13", "Ikeja").
({String product, String? city}) splitSpokenSearch(String text) {
  String tidy(String v) =>
      v.replaceFirst(RegExp(r'^(?:an?|the|some)\s+', caseSensitive: false), '').replaceAll(RegExp(r'[\s,;:.?!]+$'), '').trim();
  final t = tidy(text.replaceAll(RegExp(r'\s+'), ' ').trim().replaceFirst(_filler, ''));
  final m = _place.firstMatch(t);
  if (m != null && !RegExp(r'\d').hasMatch(m.group(2)!) && m.group(2)!.trim().split(' ').length <= 3) {
    return (product: tidy(m.group(1)!), city: m.group(2)!.trim());
  }
  return (product: t, city: null);
}
