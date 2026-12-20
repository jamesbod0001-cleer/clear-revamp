import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

/// Only a random checkout nonce is kept, scoped to account and source. No address,
/// phone, payment page, amount, card data, OTP or BVN is persisted. A new checkout
/// must still be reviewed if the server has no committed agreement for this nonce.
class CheckoutRecovery {
  const CheckoutRecovery([this.storage = const FlutterSecureStorage()]);
  final FlutterSecureStorage storage;

  String _key(String owner, String kind, String resource) =>
      'cleer.checkout.v1.${Uri.encodeComponent(owner)}.$kind.${Uri.encodeComponent(resource)}';
  Future<String?> read(String owner, String kind, String resource) =>
      storage.read(key: _key(owner, kind, resource));
  Future<String> getOrCreate(String owner, String kind, String resource) async {
    final saved = await read(owner, kind, resource);
    if (saved != null) return saved;
    final nonce = const Uuid().v4();
    // Never proceed to commit on a device where the nonce could not be saved.
    await storage.write(key: _key(owner, kind, resource), value: nonce);
    return nonce;
  }
  Future<void> clear(String owner, String kind, String resource) =>
      storage.delete(key: _key(owner, kind, resource));
}
