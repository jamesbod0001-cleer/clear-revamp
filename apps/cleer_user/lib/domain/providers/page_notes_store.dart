import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Small things this phone or browser remembers for the seller (which page notes were closed, whether the shop was
/// shared). Nothing here matters to money or safety, so a read that fails simply means "not remembered".
class LocalFlags {
  const LocalFlags({required this.read, required this.write});
  final Future<String?> Function(String key) read;
  final Future<void> Function(String key, String value) write;
}

const _storage = FlutterSecureStorage();

final localFlagsProvider = Provider<LocalFlags>((ref) => LocalFlags(
      read: (key) => _storage.read(key: key),
      write: (key, value) => _storage.write(key: key, value: value),
    ));

/// The ids of the page notes the seller has closed. Null until the saved list has been read, so a closed note does
/// not flash up while the page opens.
class PageNotesNotifier extends Notifier<Set<String>?> {
  static const key = 'page_notes_hidden';

  @override
  Set<String>? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    Set<String> hidden = const {};
    try {
      hidden = {...?(await ref.read(localFlagsProvider).read(key))?.split(',').where((s) => s.isNotEmpty)};
    } catch (_) {
      // Nothing remembered: every note shows.
    }
    if (ref.mounted) state = {...hidden, ...?state};
  }

  Future<void> _save(Set<String> hidden) async {
    state = hidden;
    try {
      await ref.read(localFlagsProvider).write(key, hidden.join(','));
    } catch (_) {
      // It stays closed for now and shows again next time, which is harmless.
    }
  }

  Future<void> hide(String id) => _save({...?state, id});
  Future<void> show(String id) => _save({...?state}..remove(id));
}

final pageNotesProvider = NotifierProvider<PageNotesNotifier, Set<String>?>(PageNotesNotifier.new);

/// Whether the seller has shared their shop from this phone at least once (for the setup checklist).
class ShopSharedNotifier extends Notifier<bool> {
  static const key = 'shop_shared_once';

  @override
  bool build() {
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      if (await ref.read(localFlagsProvider).read(key) == '1' && ref.mounted) state = true;
    } catch (_) {
      // Not remembered: the checklist row simply stays.
    }
  }

  Future<void> mark() async {
    if (state) return;
    state = true;
    try {
      await ref.read(localFlagsProvider).write(key, '1');
    } catch (_) {
      // Kept for this visit only.
    }
  }
}

final shopSharedProvider = NotifierProvider<ShopSharedNotifier, bool>(ShopSharedNotifier.new);

/// The deliveries whose parcel this phone has already seen open on the Delivery page, so the opening plays once per
/// delivery, not on every visit. Null until the saved list has been read, so an old delivery does not open again while
/// the page loads. Only a picture depends on it.
class OpenedParcelsNotifier extends Notifier<Set<String>?> {
  static const key = 'delivery_opened';

  /// The newest ones are kept; an old delivery forgotten here would only open once more.
  static const keep = 200;

  @override
  Set<String>? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    Set<String> seen = const {};
    try {
      seen = {...?(await ref.read(localFlagsProvider).read(key))?.split(',').where((s) => s.isNotEmpty)};
    } catch (_) {
      // Nothing remembered: each delivery opens once more, which is harmless.
    }
    if (ref.mounted) state = {...seen, ...?state};
  }

  Future<void> mark(String shipmentId) async {
    if (state?.contains(shipmentId) ?? false) return;
    final all = [...?state, shipmentId];
    final kept = all.length > keep ? all.sublist(all.length - keep) : all;
    state = {...kept};
    try {
      await ref.read(localFlagsProvider).write(key, kept.join(','));
    } catch (_) {
      // Remembered for this visit only.
    }
  }
}

final openedParcelsProvider = NotifierProvider<OpenedParcelsNotifier, Set<String>?>(OpenedParcelsNotifier.new);
