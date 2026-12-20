import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where a charge whose answer never came back keeps its reference, so a retry sends the same reference (and so the
/// same idempotency key) and gets that charge back instead of creating a second one. Kept on the phone, so it also
/// holds when the app was closed between the two taps.
abstract interface class UnansweredChargeStore {
  Future<({String reference, DateTime firstSentAt})?> read(String attemptKey);
  Future<void> write(String attemptKey, String reference, DateTime firstSentAt);
  Future<void> delete(String attemptKey);
}

class SecureUnansweredChargeStore implements UnansweredChargeStore {
  SecureUnansweredChargeStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _storage;

  static String _key(String attemptKey) => 'cleer.charge.unanswered.v1.$attemptKey';

  @override
  Future<({String reference, DateTime firstSentAt})?> read(String attemptKey) async {
    final raw = await _storage.read(key: _key(attemptKey));
    final parts = raw?.split('|');
    final ms = parts == null || parts.length != 2 ? null : int.tryParse(parts[1]);
    if (ms == null || parts![0].isEmpty) return null;
    return (reference: parts[0], firstSentAt: DateTime.fromMillisecondsSinceEpoch(ms));
  }

  @override
  Future<void> write(String attemptKey, String reference, DateTime firstSentAt) =>
      _storage.write(key: _key(attemptKey), value: '$reference|${firstSentAt.millisecondsSinceEpoch}');

  @override
  Future<void> delete(String attemptKey) => _storage.delete(key: _key(attemptKey));
}
