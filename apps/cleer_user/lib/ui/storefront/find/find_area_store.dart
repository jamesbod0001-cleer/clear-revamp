import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The area a buyer last searched in on Find a product, kept on this device only, so a search opened from a link
/// or the home bar runs at once instead of asking where again. Either a place from the list (with its point) or a
/// typed name. Memory only where the device store fails.
class FindAreaStore {
  FindAreaStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();
  FindAreaStore.memory() : _storage = null;
  final FlutterSecureStorage? _storage;
  static const _key = 'find_last_area';
  Map<String, dynamic>? _last;

  Future<Map<String, dynamic>?> load() async {
    if (_last != null) return _last;
    try {
      final raw = await _storage?.read(key: _key);
      if (raw != null && raw.isNotEmpty) _last = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {/* memory only */}
    return _last;
  }

  Future<void> save({String? typed, String? label, String? area, double? latitude, double? longitude}) async {
    final next = typed != null && typed.isNotEmpty
        ? {'typed': typed}
        : label != null && area != null && latitude != null && longitude != null
            ? {'label': label, 'area': area, 'latitude': latitude, 'longitude': longitude}
            : null;
    if (next == null || jsonEncode(next) == jsonEncode(_last)) return;
    _last = next;
    try {
      await _storage?.write(key: _key, value: jsonEncode(next));
    } catch (_) {/* memory only */}
  }
}

final findAreaStoreProvider = Provider<FindAreaStore>((ref) => FindAreaStore());
