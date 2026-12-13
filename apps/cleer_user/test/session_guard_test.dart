// A device signed out from "Signed-in devices" must stop working promptly: the guard re-checks the sign-in when the
// app is reopened and on a timer, and signs the device out when the sign-in service refuses it.
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/services/session_guard.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Guest extends GuestMode {
  _Guest(this.on);
  final bool on;
  @override
  bool build() => on;
}

void main() {
  SessionGuard guard({required bool valid, required List<String> log, DateTime Function()? now, bool guest = false}) {
    final container = ProviderContainer(overrides: [guestModeProvider.overrideWith(() => _Guest(guest))]);
    addTearDown(container.dispose);
    return container.read(Provider((ref) => SessionGuard(ref,
        stillValid: () async { log.add('checked'); return valid; }, signOut: () async => log.add('signed out'), now: now)));
  }

  test('a check is due when none was made, or the last one is old enough', () {
    final t = DateTime(2026, 12, 11, 10);
    expect(sessionCheckDue(null, t, CleerRules.sessionRecheck), isTrue);
    expect(sessionCheckDue(t, t.add(CleerRules.sessionRecheck - const Duration(seconds: 1)), CleerRules.sessionRecheck), isFalse);
    expect(sessionCheckDue(t, t.add(CleerRules.sessionRecheck), CleerRules.sessionRecheck), isTrue);
    expect(CleerRules.sessionRecheck, lessThanOrEqualTo(const Duration(minutes: 5)), reason: 'a signed-out device must not stay open for long');
  });

  test('the sign-in service refusing this device is recognised; other errors are not', () {
    for (final refused in ['Device does not exist.', 'Refresh Token has been revoked', 'Invalid Refresh Token', 'Refresh Token has expired', 'User does not exist.']) {
      expect(sessionEndedMessage(refused), isTrue, reason: refused);
    }
    for (final other in ['The request timed out', 'Failed host lookup', 'Too many requests', '']) {
      expect(sessionEndedMessage(other), isFalse, reason: other);
    }
  });

  test('a device whose sign-in was ended elsewhere is signed out here', () async {
    final log = <String>[];
    expect(await guard(valid: false, log: log).check(), isTrue);
    expect(log, ['checked', 'signed out']);
  });

  test('a device still signed in is left alone, and is not asked again straight away', () async {
    final log = <String>[];
    var now = DateTime(2026, 12, 11, 10);
    final g = guard(valid: true, log: log, now: () => now);
    expect(await g.check(), isFalse);
    expect(await g.check(), isFalse);
    expect(log, ['checked'], reason: 'reopening twice in a row asks once');
    now = now.add(const Duration(minutes: 1));
    await g.check();
    expect(log, ['checked', 'checked']);
  });

  test('someone only looking around (no account) is never checked or signed out', () async {
    final log = <String>[];
    expect(await guard(valid: false, log: log, guest: true).check(), isFalse);
    expect(log, isEmpty);
  });
}
