import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The kind of business the seller runs. It decides which tools the hub lists and the sample deal each screen shows.
enum BizMode { products, services, contractors, freelance }

class BizModeNotifier extends Notifier<BizMode> {
  static const _storage = FlutterSecureStorage();
  static const _key = 'business_mode';

  @override
  BizMode build() {
    _load();
    return BizMode.products;
  }

  Future<void> _load() async {
    try {
      final saved = await _storage.read(key: _key);
      for (final m in BizMode.values) {
        if (m.name == saved) state = m;
      }
    } catch (_) {
      // No device storage (tests, private browsing): the choice lasts for this session.
    }
  }

  Future<void> choose(BizMode mode) async {
    state = mode;
    try {
      await _storage.write(key: _key, value: mode.name);
    } catch (_) {}
  }
}

final bizModeProvider = NotifierProvider<BizModeNotifier, BizMode>(
  BizModeNotifier.new,
);
