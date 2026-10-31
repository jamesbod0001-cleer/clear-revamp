import 'dart:math';

/// SECURITY FIX: the old code was 3 letters + 3 digits (~7M combinations) using a
/// non-cryptographic Random — enumerable by a script. New codes are 12 chars from a
/// 32-symbol alphabet (~1.2 × 10^18) using Random.secure(), shown as XXXX-XXXX-XXXX.
/// Prefer generating on the server (createAgreement resolver) so clients can't choose codes.
class ShortCodeGenerator {
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no O/0/I/1
  static final _rng = Random.secure();

  static String generate({int length = 12}) {
    final chars = List.generate(length, (_) => _alphabet[_rng.nextInt(_alphabet.length)]).join();
    return [for (var i = 0; i < chars.length; i += 4) chars.substring(i, min(i + 4, chars.length))].join('-');
  }
}
