import 'dart:typed_data';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/security_lock_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show paymentConfigurationProvider;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/security/takeover/takeover_screens.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

/// Edge-ID-Takeover: the account locked after a payout bank change was tried from a phone that is new to it.
/// A stand-in for the server answers with sample data; no place is ever shown, because the app does not know one.

final _lockedAt = DateTime.now();

/// Ngozi's account, locked by a Tecno Spark, seen from the phone she has long used.
SecurityLock _onKnownPhone({String? device = 'Tecno Spark'}) =>
    SecurityLock(locked: true, lockedAt: _lockedAt, deviceName: device, tried: 'CHANGE_PAYOUT_BANK');

/// The same lock, seen on the Tecno Spark itself.
SecurityLock _onNewPhone() => SecurityLock(locked: true, lockedAt: _lockedAt, deviceName: 'Tecno Spark', tried: 'CHANGE_PAYOUT_BANK', thisDevice: true);

/// What the lock pages asked of the server, and what it answers.
class _Actions extends Fake implements SecurityLockActions {
  final asked = <String>[];
  String? refuseWith;
  Map<String, dynamic> faceAnswer = const {'status': 'VERIFIED', 'attemptsLeft': 2};
  SecurityLock? bankAnswer;

  void _maybeRefuse() {
    if (refuseWith != null) throw DataFailure.unknown(code: 'REFUSED', message: refuseWith);
  }

  @override
  Future<SecurityLock?> guardBankChange() async {
    asked.add('guard');
    return bankAnswer;
  }

  @override
  Future<void> itWasMe(String password) async {
    asked.add('itWasMe:$password');
    _maybeRefuse();
  }

  @override
  Future<void> secure(String password, String newPassword) async {
    asked.add('secure:$password:$newPassword');
    _maybeRefuse();
  }

  @override
  Future<Map<String, dynamic>> proveByFace({required String number, required String idType, required String selfieKey, String purpose = 'UNLOCK'}) async {
    asked.add('face:$idType:$number:$selfieKey${purpose == 'UNLOCK' ? '' : ':$purpose'}');
    _maybeRefuse();
    return faceAnswer;
  }
}

/// The server's account actions, with canned answers per action.
class _Server extends Fake implements KycRepository {
  _Server(this.answers);
  final Map<String, Map<String, dynamic>> answers;
  final asked = <String>[];
  bool down = false;

  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> accountAction(String action, [Map<String, dynamic> payload = const {}]) async {
    asked.add(action);
    if (down) return const Failure(DataFailure.unknown(code: 'UNAVAILABLE', message: 'The service is not available.'));
    return Success(answers[action] ?? const <String, dynamic>{});
  }
}

class _Guest extends GuestMode {
  _Guest(this.on);
  final bool on;
  @override
  bool build() => on;
}

ProviderContainer _container(_Server server, {required bool switchedOn, bool guest = false}) {
  final c = ProviderContainer(overrides: [
    guestModeProvider.overrideWith(() => _Guest(guest)),
    paymentConfigurationProvider.overrideWith((ref) async => {'takeoverLockEnabled': switchedOn}),
    kycRepositoryProvider.overrideWithValue(server),
  ]);
  addTearDown(c.dispose);
  return c;
}

final _selfie = Uint8List.fromList(List<int>.generate(64, (i) => i));
final _pages = [GoRoute(path: '/login', builder: (_, __) => const Scaffold(body: Text('log in page')))];

/// Overrides for the pages: the server stand-in, a selfie that is "taken" at once, and an upload that names its key.
List<Override> _app(_Actions actions, {List<String>? log, bool uploadFails = false, bool noSelfie = false}) => [
      securityLockActionsProvider.overrideWithValue(actions),
      selfiePickerProvider.overrideWithValue(() async => noSelfie ? null : _selfie),
      selfieUploadProvider.overrideWithValue((ref, jpeg) async {
        if (uploadFails) throw StateError('offline');
        log?.add('uploaded:${jpeg.length}');
        return 'kyc/eu-west-1:ngozi/selfie/1.jpg';
      }),
      lockSignOutProvider.overrideWithValue(() async => log?.add('signed out')),
    ];

Finder _field(String key) => find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField));
bool _enabled(WidgetTester tester, String key) => tester.widget<KitPrimaryButton>(find.byKey(Key(key))).onPressed != null;

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await settle(tester);
}

void main() {
  group('The lock, as the server describes it', () {
    test('reads when, which device, and whether this is the phone that set it off', () {
      final lock = SecurityLock.fromJson({'locked': true, 'lockedAt': '2026-12-08T09:14:00.000Z', 'deviceName': 'Tecno Spark', 'tried': 'CHANGE_PAYOUT_BANK', 'thisDevice': true});
      expect(lock.locked, isTrue);
      expect(lock.lockedAt, DateTime.utc(2026, 12, 8, 9, 14));
      expect(lock.deviceName, 'Tecno Spark');
      expect(lock.tried, 'CHANGE_PAYOUT_BANK');
      expect(lock.thisDevice, isTrue);
    });

    test('an account that is not locked reads as unlocked, whatever else is missing', () {
      final lock = SecurityLock.fromJson({'locked': false});
      expect(lock.locked, isFalse);
      expect(lock.lockedAt, isNull);
      expect(lock.thisDevice, isFalse);
      expect(SecurityLock.none.locked, isFalse);
    });

    test('while the server has it switched off, the app never asks and nothing is locked', () async {
      final server = _Server({'securityLock': {'locked': true}, 'bankChangeGuard': {'allowed': false, 'locked': true}});
      final c = _container(server, switchedOn: false);
      expect((await c.read(securityLockProvider.future)).locked, isFalse);
      expect(await c.read(securityLockActionsProvider).guardBankChange(), isNull);
      expect(server.asked, isEmpty);
    });

    test('someone looking around without an account is never asked', () async {
      final server = _Server({'securityLock': {'locked': true}});
      final c = _container(server, switchedOn: true, guest: true);
      expect((await c.read(securityLockProvider.future)).locked, isFalse);
      expect(server.asked, isEmpty);
    });

    test('switched on, the app asks the server on opening and shows what it says', () async {
      final server = _Server({
        'securityLock': {'enabled': true, 'locked': true, 'lockedAt': '2026-12-08T09:14:00.000Z', 'deviceName': 'Tecno Spark', 'tried': 'CHANGE_PAYOUT_BANK', 'thisDevice': false},
      });
      final c = _container(server, switchedOn: true);
      final lock = await c.read(securityLockProvider.future);
      expect(lock.locked, isTrue);
      expect(lock.deviceName, 'Tecno Spark');
      expect(lock.thisDevice, isFalse);
      expect(server.asked, ['securityLock']);
    });

    test('a bank change the server allows carries on', () async {
      final server = _Server({'bankChangeGuard': {'allowed': true}});
      final c = _container(server, switchedOn: true);
      expect(await c.read(securityLockActionsProvider).guardBankChange(), isNull);
      expect(server.asked, ['bankChangeGuard']);
    });

    test('a bank change the server refuses comes back with the lock to show', () async {
      final server = _Server({
        'bankChangeGuard': {'allowed': false, 'locked': true, 'lockedAt': '2026-12-08T09:14:00.000Z', 'deviceName': 'Tecno Spark', 'tried': 'CHANGE_PAYOUT_BANK', 'thisDevice': true},
      });
      final c = _container(server, switchedOn: true);
      final lock = await c.read(securityLockActionsProvider).guardBankChange();
      expect(lock, isNotNull);
      expect(lock!.locked, isTrue);
      expect(lock.thisDevice, isTrue);
      expect(lock.deviceName, 'Tecno Spark');
    });

    test('when the server cannot be asked, the bank is not added on a guess', () async {
      final server = _Server(const {})..down = true;
      final c = _container(server, switchedOn: true);
      await expectLater(c.read(securityLockActionsProvider).guardBankChange(), throwsA(isA<DataFailure>()));
      expect(server.asked, ['bankChangeGuard']);
    });

    test('when the switch itself can’t be read, the server is still asked', () async {
      final server = _Server({'bankChangeGuard': {'allowed': false, 'locked': true, 'thisDevice': true}});
      final c = ProviderContainer(overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        paymentConfigurationProvider.overrideWith((ref) async => throw StateError('offline')),
        kycRepositoryProvider.overrideWithValue(server),
      ]);
      addTearDown(c.dispose);
      expect((await c.read(securityLockActionsProvider).guardBankChange())?.locked, isTrue);
      expect(server.asked, ['bankChangeGuard']);
    });

    test('the unlock answers go to the server as account actions', () async {
      final server = _Server({'lockItWasMe': {'ok': true}, 'lockSecure': {'ok': true}});
      final c = _container(server, switchedOn: true);
      await c.read(securityLockActionsProvider).itWasMe('Market-day-2026');
      await c.read(securityLockActionsProvider).secure('Market-day-2026', 'Brand-new-pass-1');
      expect(server.asked, ['lockItWasMe', 'lockSecure']);
      server.down = true;
      await expectLater(c.read(securityLockActionsProvider).itWasMe('guess'), throwsA(isA<DataFailure>()));
    });
  });

  group('What the page says when a proof does not pass', () {
    testWidgets('each reason has its own sentence', (tester) async {
      await pumpScreen(tester, const SizedBox.shrink());
      expect(faceProofFailure('NOT_YOUR_ID'), 'That is not the ID this account is verified with.');
      for (final reason in ['FACE_MISMATCH', 'LIVENESS_FAILED', 'FACE_NOT_DETECTED', 'MULTIPLE_FACES']) {
        expect(faceProofFailure(reason), 'The selfie did not match the ID. Try again in good light, with nothing covering your face.', reason: reason);
      }
      expect(faceProofFailure('PROVIDER_DOWN'), 'We couldn’t confirm it’s you. Try again, or ask Cleer Support.');
      expect(faceProofFailure(null), 'We couldn’t confirm it’s you. Try again, or ask Cleer Support.');
    });
  });

  group('Edge-ID-Takeover on a phone the account has long used', () {
    testWidgets('says what happened, which device, and that no money moved', (tester) async {
      await pumpScreen(tester, TakeoverScreen(lock: _onKnownPhone()), overrides: _app(_Actions()));
      await settle(tester);
      expect(find.text('We locked your account to protect it'), findsOneWidget);
      expect(find.text('Someone signed in from a new phone and tried to change your payout bank. We stopped it.'), findsOneWidget);
      final facts = find.byKey(const Key('lock-facts'));
      for (final part in ['New device', 'Tecno Spark', 'When', 'Tried to', 'Change payout bank', 'Money moved', 'None']) {
        expect(find.descendant(of: facts, matching: find.text(part)), findsOneWidget, reason: part);
      }
      // The time is today's; no place is named anywhere on the page.
      expect(find.descendant(of: facts, matching: find.textContaining('Today')), findsOneWidget);
      expect(find.textContaining('Kano'), findsNothing);
      expect(find.text('Money in your deals stays held and payouts are paused until you unlock.'), findsOneWidget);
      expect(find.text('It was me'), findsOneWidget);
      expect(find.text('It wasn’t me: secure my account'), findsOneWidget);
      expect(find.byKey(const Key('lock-known-phone')), findsNothing);
    });

    testWidgets('a device the sign-in service has no name for is simply not named', (tester) async {
      await pumpScreen(tester, TakeoverScreen(lock: _onKnownPhone(device: null)), overrides: _app(_Actions()));
      await settle(tester);
      expect(find.text('New device'), findsNothing);
      expect(find.text('Change payout bank'), findsOneWidget);
    });

    testWidgets('"It was me" asks for the password, unlocks, and closes', (tester) async {
      final actions = _Actions();
      await pumpScreen(tester, TakeoverScreen(lock: _onKnownPhone()), overrides: _app(actions));
      await settle(tester);
      await _tap(tester, 'lock-it-was-me');
      expect(find.text('Enter your password to unlock'), findsOneWidget);
      expect(_enabled(tester, 'lock-password-submit'), isFalse);
      await tester.enterText(_field('lock-password'), 'Market-day-2026');
      await settle(tester);
      expect(_enabled(tester, 'lock-password-submit'), isTrue);
      await _tap(tester, 'lock-password-submit');
      expect(actions.asked, ['itWasMe:Market-day-2026']);
      expect(find.text('Your account is unlocked.'), findsOneWidget);
      expect(find.text('Enter your password to unlock'), findsNothing);
    });

    testWidgets('a wrong password says so and unlocks nothing', (tester) async {
      final actions = _Actions()..refuseWith = 'That password is not right.';
      await pumpScreen(tester, TakeoverScreen(lock: _onKnownPhone()), overrides: _app(actions));
      await settle(tester);
      await _tap(tester, 'lock-it-was-me');
      await tester.enterText(_field('lock-password'), 'guess');
      await settle(tester);
      await _tap(tester, 'lock-password-submit');
      expect(find.descendant(of: find.byKey(const Key('lock-error')), matching: find.text('That password is not right.')), findsOneWidget);
      expect(find.text('Enter your password to unlock'), findsOneWidget);
      expect(find.text('Your account is unlocked.'), findsNothing);
      // Trying again with the right one works.
      actions.refuseWith = null;
      await tester.enterText(_field('lock-password'), 'Market-day-2026');
      await settle(tester);
      await _tap(tester, 'lock-password-submit');
      expect(actions.asked, ['itWasMe:guess', 'itWasMe:Market-day-2026']);
      expect(find.text('Your account is unlocked.'), findsOneWidget);
    });

    testWidgets('"It wasn’t me" sets a new password, signs out, and lands on log in', (tester) async {
      final actions = _Actions();
      final log = <String>[];
      await pumpScreen(tester, TakeoverScreen(lock: _onKnownPhone()), overrides: _app(actions, log: log), extraRoutes: _pages);
      await settle(tester);
      await _tap(tester, 'lock-not-me');
      expect(find.text('Secure your account'), findsOneWidget);
      expect(find.text('Choose a new password. Every phone is signed out, the new phone is removed, and you log in again with the new password.'), findsOneWidget);
      expect(_enabled(tester, 'lock-secure-submit'), isFalse);

      await tester.enterText(_field('lock-current-password'), 'Market-day-2026');
      // Too weak for the sign-in rules: no capital letter, no number.
      await tester.enterText(_field('lock-new-password'), 'brandnewpass');
      await settle(tester);
      expect(_enabled(tester, 'lock-secure-submit'), isFalse);
      // The password in use now is not a new one.
      await tester.enterText(_field('lock-new-password'), 'Market-day-2026');
      await settle(tester);
      expect(_enabled(tester, 'lock-secure-submit'), isFalse);

      await tester.enterText(_field('lock-new-password'), 'Brand-new-pass-1');
      await settle(tester);
      expect(_enabled(tester, 'lock-secure-submit'), isTrue);
      await _tap(tester, 'lock-secure-submit');
      expect(actions.asked, ['secure:Market-day-2026:Brand-new-pass-1']);
      expect(log, ['signed out']);
      expect(find.text('log in page'), findsOneWidget);
    });

    testWidgets('when the server refuses to secure the account, nobody is signed out', (tester) async {
      final actions = _Actions()..refuseWith = 'That password is not right.';
      final log = <String>[];
      await pumpScreen(tester, TakeoverScreen(lock: _onKnownPhone()), overrides: _app(actions, log: log), extraRoutes: _pages);
      await settle(tester);
      await _tap(tester, 'lock-not-me');
      await tester.enterText(_field('lock-current-password'), 'guess');
      await tester.enterText(_field('lock-new-password'), 'Brand-new-pass-1');
      await settle(tester);
      await _tap(tester, 'lock-secure-submit');
      expect(find.text('That password is not right.'), findsOneWidget);
      expect(log, isEmpty);
      expect(find.text('log in page'), findsNothing);
    });
  });

  group('Edge-ID-Takeover on the phone that set it off', () {
    testWidgets('offers only a proof of who you are, and says why', (tester) async {
      await pumpScreen(tester, TakeoverScreen(lock: _onNewPhone()), overrides: _app(_Actions()));
      await settle(tester);
      expect(find.text('This phone is new to your account, and a payout bank change was tried from it. We stopped it.'), findsOneWidget);
      expect(find.text('It was me'), findsOneWidget);
      expect(find.byKey(const Key('lock-not-me')), findsNothing);
      expect(
        find.text('To secure the account against someone else, use a phone you have used Cleer on before. On this phone you can only prove it’s you.'),
        findsOneWidget,
      );
    });

    testWidgets('the password is never asked for: the ID number and a selfie unlock', (tester) async {
      final actions = _Actions();
      final log = <String>[];
      await pumpScreen(tester, TakeoverScreen(lock: _onNewPhone()), overrides: _app(actions, log: log));
      await settle(tester);
      await _tap(tester, 'lock-it-was-me');
      expect(find.text('Prove it’s you'), findsOneWidget);
      expect(find.text('Enter your password to unlock'), findsNothing);
      expect(find.text('Your NIN'), findsOneWidget);
      expect(_enabled(tester, 'lock-face-submit'), isFalse);

      // Ten digits is not an ID number, and letters are not typed at all.
      await tester.enterText(find.byKey(const Key('lock-face-number')), '7012345678');
      await settle(tester);
      expect(_enabled(tester, 'lock-face-submit'), isFalse);
      await tester.enterText(find.byKey(const Key('lock-face-number')), '70123456789');
      await settle(tester);
      expect(_enabled(tester, 'lock-face-submit'), isFalse, reason: 'no selfie yet');

      expect(find.text('Take a selfie'), findsOneWidget);
      await _tap(tester, 'lock-face-selfie');
      expect(find.text('Selfie ready'), findsOneWidget);
      expect(find.text('Take it again'), findsOneWidget);
      expect(_enabled(tester, 'lock-face-submit'), isTrue);

      await _tap(tester, 'lock-face-submit');
      expect(log, ['uploaded:64']);
      expect(actions.asked, ['face:NIN:70123456789:kyc/eu-west-1:ngozi/selfie/1.jpg']);
      expect(find.text('Your account is unlocked.'), findsOneWidget);
      expect(find.text('Prove it’s you'), findsNothing);
    });

    testWidgets('a BVN is sent as a BVN', (tester) async {
      final actions = _Actions();
      await pumpScreen(tester, TakeoverScreen(lock: _onNewPhone()), overrides: _app(actions));
      await settle(tester);
      await _tap(tester, 'lock-it-was-me');
      await tester.tap(find.text('BVN'));
      await settle(tester);
      expect(find.text('Your BVN'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('lock-face-number')), '22123456789');
      await settle(tester);
      await _tap(tester, 'lock-face-selfie');
      await _tap(tester, 'lock-face-submit');
      expect(actions.asked, ['face:BVN:22123456789:kyc/eu-west-1:ngozi/selfie/1.jpg']);
    });

    testWidgets('someone else’s ID does not unlock, and the tries left are shown', (tester) async {
      final actions = _Actions()..faceAnswer = const {'status': 'FAILED', 'reason': 'NOT_YOUR_ID', 'attemptsLeft': 2};
      await pumpScreen(tester, TakeoverScreen(lock: _onNewPhone()), overrides: _app(actions));
      await settle(tester);
      await _tap(tester, 'lock-it-was-me');
      await tester.enterText(find.byKey(const Key('lock-face-number')), '70999999999');
      await settle(tester);
      await _tap(tester, 'lock-face-selfie');
      await _tap(tester, 'lock-face-submit');
      expect(find.text('That is not the ID this account is verified with. 2 tries left today.'), findsOneWidget);
      expect(find.text('Your account is unlocked.'), findsNothing);
      expect(find.text('Prove it’s you'), findsOneWidget);
      // The selfie that did not pass is dropped: a new one is needed before trying again.
      expect(find.text('Take a selfie'), findsOneWidget);
      expect(_enabled(tester, 'lock-face-submit'), isFalse);
    });

    testWidgets('a face that does not match says so, down to the last try', (tester) async {
      final actions = _Actions()..faceAnswer = const {'status': 'FAILED', 'reason': 'FACE_MISMATCH', 'attemptsLeft': 1};
      await pumpScreen(tester, TakeoverScreen(lock: _onNewPhone()), overrides: _app(actions));
      await settle(tester);
      await _tap(tester, 'lock-it-was-me');
      await tester.enterText(find.byKey(const Key('lock-face-number')), '70123456789');
      await settle(tester);
      await _tap(tester, 'lock-face-selfie');
      await _tap(tester, 'lock-face-submit');
      expect(find.text('The selfie did not match the ID. Try again in good light, with nothing covering your face. 1 try left today.'), findsOneWidget);

      actions.faceAnswer = const {'status': 'FAILED', 'reason': 'FACE_MISMATCH', 'attemptsLeft': 0};
      await _tap(tester, 'lock-face-selfie');
      await _tap(tester, 'lock-face-submit');
      expect(find.text('The selfie did not match the ID. Try again in good light, with nothing covering your face. No tries left today.'), findsOneWidget);

      // The server's own sentence shows once the day's tries are used up.
      actions.refuseWith = 'You have tried a few times today. Try again tomorrow, or contact Cleer Support.';
      await _tap(tester, 'lock-face-selfie');
      await _tap(tester, 'lock-face-submit');
      expect(find.text('You have tried a few times today. Try again tomorrow, or contact Cleer Support.'), findsOneWidget);
    });

    testWidgets('a selfie that cannot be uploaded is not sent for checking', (tester) async {
      final actions = _Actions();
      await pumpScreen(tester, TakeoverScreen(lock: _onNewPhone()), overrides: _app(actions, uploadFails: true));
      await settle(tester);
      await _tap(tester, 'lock-it-was-me');
      await tester.enterText(find.byKey(const Key('lock-face-number')), '70123456789');
      await settle(tester);
      await _tap(tester, 'lock-face-selfie');
      await _tap(tester, 'lock-face-submit');
      expect(find.text('We couldn’t upload your selfie. Check your connection and try again.'), findsOneWidget);
      expect(actions.asked, isEmpty);
    });

    testWidgets('backing out of the camera changes nothing', (tester) async {
      await pumpScreen(tester, TakeoverScreen(lock: _onNewPhone()), overrides: _app(_Actions(), noSelfie: true));
      await settle(tester);
      await _tap(tester, 'lock-it-was-me');
      await _tap(tester, 'lock-face-selfie');
      expect(find.text('Take a selfie'), findsOneWidget);
      expect(find.byKey(const Key('lock-error')), findsNothing);
    });
  });

  group('Opening the lock page', () {
    Widget host(SecurityLock? known, List<bool> shown) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              key: const Key('open'),
              onPressed: () async => shown.add(await showLockIfLocked(context, ref, known: known)),
              child: const Text('open'),
            ),
          ),
        );

    testWidgets('a locked account opens on the lock page, which cannot be swiped away', (tester) async {
      final shown = <bool>[];
      await pumpScreen(tester, host(_onKnownPhone(), shown), overrides: _app(_Actions()));
      await _tap(tester, 'open');
      expect(find.text('We locked your account to protect it'), findsOneWidget);
      // The system back gesture leaves it in place.
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('We locked your account to protect it'), findsOneWidget);
      expect(shown, isEmpty, reason: 'still open');
    });

    testWidgets('unlocking closes it and hands back to what was underneath', (tester) async {
      final shown = <bool>[];
      await pumpScreen(tester, host(_onKnownPhone(), shown), overrides: _app(_Actions()));
      await _tap(tester, 'open');
      await _tap(tester, 'lock-it-was-me');
      await tester.enterText(_field('lock-password'), 'Market-day-2026');
      await settle(tester);
      await _tap(tester, 'lock-password-submit');
      expect(find.text('We locked your account to protect it'), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(shown, [true]);
    });

    testWidgets('an account that is not locked shows nothing', (tester) async {
      final shown = <bool>[];
      await pumpScreen(tester, host(SecurityLock.none, shown), overrides: _app(_Actions()));
      await _tap(tester, 'open');
      expect(find.text('We locked your account to protect it'), findsNothing);
      expect(shown, [false]);
    });

    testWidgets('with nothing known, the app asks the server; switched off, that is never a lock', (tester) async {
      final shown = <bool>[];
      final server = _Server({'securityLock': {'locked': true}});
      await pumpScreen(tester, host(null, shown), overrides: [
        ..._app(_Actions()),
        guestModeProvider.overrideWith(() => _Guest(false)),
        paymentConfigurationProvider.overrideWith((ref) async => {'takeoverLockEnabled': false}),
        kycRepositoryProvider.overrideWithValue(server),
      ]);
      await _tap(tester, 'open');
      expect(find.text('We locked your account to protect it'), findsNothing);
      expect(shown, [false]);
      expect(server.asked, isEmpty);
    });
  });

  group('A bank change from a phone the server can’t identify', () {
    Widget host(void Function(bool) done) => Consumer(
          builder: (context, ref, _) => TextButton(key: const Key('change-bank'), onPressed: () async => done(await proveForBankChange(context, ref)), child: const Text('Change bank')),
        );

    testWidgets('asks for the account’s ID and a selfie in its own words, and a pass lets the change through', (tester) async {
      final actions = _Actions();
      final results = <bool>[];
      await pumpScreen(tester, host(results.add), overrides: _app(actions));
      await settle(tester);
      await tester.tap(find.byKey(const Key('change-bank')));
      await settle(tester);
      expect(find.text('Confirm it’s you'), findsOneWidget);
      expect(find.textContaining('We can’t recognise this phone'), findsOneWidget);
      expect(find.text('Check and continue'), findsOneWidget);
      expect(find.text('Check and unlock'), findsNothing);
      await tester.enterText(find.byKey(const Key('lock-face-number')), '70123456789');
      await _tap(tester, 'lock-face-selfie');
      await _tap(tester, 'lock-face-submit');
      expect(actions.asked, ['face:NIN:70123456789:kyc/eu-west-1:ngozi/selfie/1.jpg:BANK_CHANGE']);
      expect(results, [true]);
      expect(find.text('Confirm it’s you'), findsNothing);
    });

    testWidgets('a last failed try closes the page without a pass, so the bank form shows the lock', (tester) async {
      final actions = _Actions()..faceAnswer = const {'status': 'FAILED', 'reason': 'FACE_MISMATCH', 'attemptsLeft': 0, 'locked': true};
      final results = <bool>[];
      await pumpScreen(tester, host(results.add), overrides: _app(actions));
      await settle(tester);
      await tester.tap(find.byKey(const Key('change-bank')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('lock-face-number')), '70123456789');
      await _tap(tester, 'lock-face-selfie');
      await _tap(tester, 'lock-face-submit');
      expect(results, [false]);
      expect(find.text('Confirm it’s you'), findsNothing);
    });
  });
}
