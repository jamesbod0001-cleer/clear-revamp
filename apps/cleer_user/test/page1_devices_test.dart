import 'package:amplify_flutter/amplify_flutter.dart' show AuthDevice;
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/services/device_management_service.dart';
import 'package:cleer/domain/services/money_check.dart';
import 'package:cleer/ui/profile/account_security/widgets/new_device_screen.dart';
import 'package:cleer/ui/profile/account_security/widgets/signed_in_devices_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show Override;

import 'screenshots/harness.dart';

/// Signed-in devices, and "Is this your phone?" on a phone that is new to the account. A stand-in for the sign-in
/// service lists sample phones; no place is ever shown, because the app does not know one.

final _now = DateTime.now();

/// One device as the sign-in service describes it.
class _Device extends Fake implements AuthDevice {
  _Device(this.id, this.name, {DateTime? lastUsed, DateTime? firstUsed, bool? confirmed})
      : _json = {
          'id': id,
          'lastAuthenticatedDate': lastUsed?.millisecondsSinceEpoch,
          'createdDate': firstUsed?.millisecondsSinceEpoch,
          'attributes': {if (confirmed != null) 'dev:device_remembered_status': confirmed ? 'remembered' : 'not_remembered'},
        };
  @override
  final String id;
  @override
  final String? name;
  final Map<String, Object?> _json;
  @override
  Map<String, Object?> toJson() => _json;
}

/// The sign-in service's list of devices, and what was asked of it.
class _Devices extends DeviceManagementService {
  _Devices(this.devices, {this.currentId = 'this', this.labels = const {}});
  List<AuthDevice> devices;
  String? currentId;
  Map<String, String> labels;
  bool fail = false;
  final forgotten = <String>[];
  int confirmedThisPhone = 0, leftThisPhone = 0;

  @override
  Future<DeviceInventory> load() async {
    if (fail) throw StateError('The sign-in service is not available.');
    return DeviceInventory([...devices], currentId, labels);
  }

  @override
  Future<void> forget(AuthDevice device) async {
    forgotten.add(device.id);
    devices = [for (final d in devices) if (d.id != device.id) d];
  }

  @override
  Future<void> rememberCurrent() async => confirmedThisPhone++;

  int everywhere = 0;
  @override
  Future<void> signOutEverywhere() async => everywhere++;

  @override
  Future<void> leaveThisDevice() async => leftThisPhone++;
}

_Device _iphone({bool? confirmed = true}) => _Device('this', 'iPhone 14', lastUsed: _now, firstUsed: _now, confirmed: confirmed);
_Device _tecno() => _Device('tecno', 'Tecno Camon 20', lastUsed: _now.subtract(const Duration(days: 2, hours: 1)), firstUsed: _now.subtract(const Duration(days: 90)), confirmed: true);
_Device _chrome() => _Device('chrome', 'Chrome on Windows', lastUsed: _now.subtract(const Duration(days: 21, hours: 1)), firstUsed: _now.subtract(const Duration(days: 200)), confirmed: true);

/// The real service, with only the sign-in service's device list stood in for.
class _ListedDevices extends DeviceManagementService {
  _ListedDevices(this.devices, {super.accountAction, super.signOutHere});
  final List<AuthDevice> devices;
  final forgotten = <String>[];
  bool forgetFails = false;

  @override
  Future<DeviceInventory> load() async => DeviceInventory([...devices], 'this');

  @override
  Future<void> forget(AuthDevice device) async {
    if (forgetFails) throw StateError('The sign-in service is not available.');
    forgotten.add(device.id);
  }
}

class _Guest extends GuestMode {
  _Guest(this.on);
  final bool on;
  @override
  bool build() => on;
}

List<Override> _app(_Devices service) => [
      guestModeProvider.overrideWith(() => _Guest(false)),
      deviceManagementServiceProvider.overrideWithValue(service),
    ];

final _pages = [GoRoute(path: '/login', builder: (_, __) => const Scaffold(body: Text('log in page')))];

Future<void> _clear(WidgetTester tester) => tester.pumpWidget(const SizedBox.shrink());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('what the sign-in service says about a device', () {
    test('when it was first and last used, and whether it has been confirmed', () {
      final facts = deviceFacts(_tecno());
      expect(_now.difference(facts.lastUsed!).inDays, 2);
      expect(_now.difference(facts.firstUsed!).inDays, 90);
      expect(facts.confirmed, isTrue);
      expect(deviceFacts(_iphone(confirmed: false)).confirmed, isFalse);
      // Nothing said is nothing known: never assumed either way.
      final bare = deviceFacts(_Device('x', null));
      expect(bare.lastUsed, isNull);
      expect(bare.firstUsed, isNull);
      expect(bare.confirmed, isNull);
    });

    test('a browser is told from a phone by its name', () {
      expect(looksLikeBrowser('Chrome on Windows'), isTrue);
      expect(looksLikeBrowser('Safari'), isTrue);
      expect(looksLikeBrowser('Tecno Camon 20'), isFalse);
      expect(looksLikeBrowser('iPhone 14'), isFalse);
      expect(looksLikeBrowser(null), isFalse);
    });
  });

  group('signed-in devices', () {
    testWidgets('as designed, with no place shown', (tester) async {
      final service = _Devices([_iphone(), _tecno(), _chrome()]);
      await pumpScreen(tester, const SignedInDevicesScreen(), size: const Size(390, 1200), overrides: _app(service));
      expect(find.text('Signed-in devices'), findsOneWidget);
      expect(find.text('Manage the phones signed in to your account.'), findsOneWidget);
      final here = find.byKey(const Key('device-this'));
      for (final part in ['iPhone 14', 'Active now', 'This phone']) {
        expect(find.descendant(of: here, matching: find.text(part)), findsOneWidget, reason: part);
      }
      // This phone can't sign itself out from here.
      expect(find.byKey(const Key('device-sign-out-this')), findsNothing);
      final tecno = find.byKey(const Key('device-tecno'));
      for (final part in ['Tecno Camon 20', '2 days ago', 'Sign out']) {
        expect(find.descendant(of: tecno, matching: find.text(part)), findsOneWidget, reason: part);
      }
      final chrome = find.byKey(const Key('device-chrome'));
      for (final part in ['Chrome on Windows', '3 weeks ago', 'Sign out']) {
        expect(find.descendant(of: chrome, matching: find.text(part)), findsOneWidget, reason: part);
      }
      expect(
        find.text('Don’t recognise a device? Sign it out, then change your password. A signed-out device is signed out when Cleer is next opened on it, or within a few minutes if it is already open. Releases always need your password.'),
        findsOneWidget,
      );
      expect(find.text('Sign out of all other devices'), findsOneWidget);
      for (final place in ['Lagos', 'Abuja', 'Kano', 'Nigeria']) {
        expect(find.textContaining(place), findsNothing, reason: place);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('signing one device out leaves the others, and marks it', (tester) async {
      final service = _Devices([_iphone(), _tecno(), _chrome()]);
      await pumpScreen(tester, const SignedInDevicesScreen(), size: const Size(390, 1200), overrides: _app(service));
      await tester.tap(find.byKey(const Key('device-sign-out-tecno')));
      await tester.pumpAndSettle();
      expect(service.forgotten, ['tecno']);
      expect(find.descendant(of: find.byKey(const Key('device-tecno')), matching: find.text('Signed out')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('device-chrome')), matching: find.text('Sign out')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('device-this')), matching: find.text('This phone')), findsOneWidget);
      // A device already signed out can't be signed out twice.
      await tester.tap(find.byKey(const Key('device-sign-out-tecno')), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(service.forgotten, ['tecno']);
    });

    testWidgets('"Sign out of all other devices" asks first, then ends every sign-in, this phone\'s too', (tester) async {
      final service = _Devices([_iphone(), _tecno(), _chrome()]);
      await pumpScreen(tester, const SignedInDevicesScreen(), size: const Size(390, 1200), overrides: _app(service));
      await tester.tap(find.byKey(const Key('devices-sign-out-others')));
      await tester.pumpAndSettle();
      expect(find.textContaining('this phone too'), findsOneWidget);
      await tester.tap(find.byKey(const Key('devices-sign-out-cancel')));
      await tester.pumpAndSettle();
      expect(service.everywhere, 0, reason: 'nothing happens without saying yes');
      await tester.tap(find.byKey(const Key('devices-sign-out-others')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('devices-sign-out-confirm')));
      await tester.pumpAndSettle();
      expect(service.everywhere, 1);
      expect(service.forgotten, isEmpty, reason: 'not device by device: that missed sign-ins with no device');
      expect(find.text('Every device is signed out. Sign in again to carry on.'), findsOneWidget);
    });

    testWidgets('with only this phone listed, every other sign-in can still be ended: a browser has no device to list', (tester) async {
      final service = _Devices([_iphone()]);
      await pumpScreen(tester, const SignedInDevicesScreen(), size: const Size(390, 1200), overrides: _app(service));
      expect(find.text('Sign out'), findsNothing);
      await tester.tap(find.byKey(const Key('devices-sign-out-others')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('devices-sign-out-confirm')));
      await tester.pumpAndSettle();
      expect(service.everywhere, 1);
    });

    testWidgets('a device with no last-used time shows its name alone, and a failure offers another try', (tester) async {
      final service = _Devices([_iphone(), _Device('old', 'Old phone')]);
      await pumpScreen(tester, const SignedInDevicesScreen(), size: const Size(390, 1200), overrides: _app(service));
      expect(find.descendant(of: find.byKey(const Key('device-old')), matching: find.textContaining('ago')), findsNothing);

      await _clear(tester);
      final down = _Devices([_iphone()])..fail = true;
      await pumpScreen(tester, const SignedInDevicesScreen(), size: const Size(390, 1200), overrides: _app(down));
      expect(find.text('Try again'), findsOneWidget);
      down.fail = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('iPhone 14'), findsOneWidget);
    });
  });

  group('signing out everywhere', () {
    test('every sign-in on the account is ended by the server, the listed devices are tidied away, and this phone signs out', () async {
      final log = <String>[];
      final service = _ListedDevices(
        [_iphone(), _tecno(), _chrome()],
        accountAction: (action, payload) async {
          log.add(action);
          return {'ok': true};
        },
        signOutHere: () async => log.add('signed out here'),
      );
      await service.signOutEverywhere();
      expect(service.forgotten, ['tecno', 'chrome'], reason: 'never this phone, or it would be new to the account next time');
      expect(log, ['signOutEverywhere', 'signed out here']);
    });

    test('a device that can\'t be forgotten doesn\'t stop the sign-out, but a refused sign-out is reported', () async {
      final log = <String>[];
      final service = _ListedDevices([_iphone(), _tecno()], accountAction: (action, payload) async {
        log.add(action);
        return {'ok': true};
      }, signOutHere: () async => log.add('signed out here'))
        ..forgetFails = true;
      await service.signOutEverywhere();
      expect(log, ['signOutEverywhere', 'signed out here']);

      final refused = _ListedDevices([_iphone()], accountAction: (action, payload) async => throw StateError('down'), signOutHere: () async => log.add('wrongly signed out'));
      await expectLater(refused.signOutEverywhere(), throwsStateError);
      expect(log.last, 'signed out here', reason: 'this phone stays signed in when the others could not be signed out');
    });
  });

  group('device names', () {
    testWidgets('a phone the sign-in service has no name for shows the name it sent when it signed in', (tester) async {
      final service = _Devices([_iphone(), _Device('tecno', null, lastUsed: _now.subtract(const Duration(days: 2)))], labels: {'tecno': 'Tecno Camon 20 · Android 14'});
      await pumpScreen(tester, const SignedInDevicesScreen(), size: const Size(390, 1200), overrides: _app(service));
      expect(find.descendant(of: find.byKey(const Key('device-tecno')), matching: find.text('Tecno Camon 20 · Android 14')), findsOneWidget);
      // The sign-in service's own name still comes first.
      final named = _Device('a', 'iPhone 14');
      expect(DeviceInventory([named], 'a', const {'a': 'Something else'}).nameOf(named), 'iPhone 14');
    });

    test('"This is my phone" is asked of the server, which goes by this sign-in\'s own device', () async {
      final asked = <String>[];
      final service = DeviceManagementService(accountAction: (action, payload) async {
        asked.add(action);
        return {'ok': true};
      });
      await service.rememberCurrent();
      expect(asked, ['rememberThisDevice']);
    });
  });

  group('is this phone new to the account?', () {
    Future<NewDeviceCheck> check(_Devices service, {bool guest = false}) async {
      final container = ProviderContainer(overrides: [guestModeProvider.overrideWith(() => _Guest(guest)), deviceManagementServiceProvider.overrideWithValue(service)]);
      addTearDown(container.dispose);
      // Listened to, so the answer is kept until it has been read.
      final sub = container.listen(newDeviceProvider, (_, __) {});
      try {
        return await container.read(newDeviceProvider.future);
      } finally {
        sub.close();
      }
    }

    test('a phone the account has used before, already confirmed, is not asked', () async {
      final service = _Devices([_iphone(), _tecno()]);
      final r = await check(service);
      expect(r.ask, isNull);
      expect(r.confirmed, isTrue);
      expect(service.confirmedThisPhone, 0);
    });

    test('the first phone an account is ever used on is its owner’s: confirmed without asking', () async {
      final service = _Devices([_iphone(confirmed: false)]);
      final r = await check(service);
      expect(r.ask, isNull);
      expect(r.confirmed, isTrue);
      expect(service.confirmedThisPhone, 1);
    });

    test('a new phone on an account that has another device is asked', () async {
      final service = _Devices([_iphone(confirmed: false), _tecno()]);
      final r = await check(service);
      expect(r.ask?.id, 'this');
      expect(r.confirmed, isFalse);
      expect(service.confirmedThisPhone, 0);
    });

    test('nobody is asked when the service can’t say, can’t be reached, or in the preview', () async {
      for (final service in [
        _Devices([_iphone(confirmed: null), _tecno()]),
        _Devices([_iphone(confirmed: false), _tecno()])..fail = true,
        _Devices([_tecno()]), // this phone is not in the list
      ]) {
        final r = await check(service);
        expect(r.ask, isNull);
        expect(r.confirmed, isFalse);
        expect(service.confirmedThisPhone, 0);
      }
      final preview = await check(_Devices([_iphone(confirmed: false), _tecno()]), guest: true);
      expect(preview.ask, isNull);
    });
  });

  group('"Is this your phone?"', () {
    testWidgets('as designed, with the device and the time and no place', (tester) async {
      final service = _Devices([_iphone(confirmed: false), _tecno()]);
      await pumpScreen(tester, NewDeviceScreen(device: _iphone(confirmed: false)), overrides: _app(service), extraRoutes: _pages);
      expect(find.text('Is this your phone?'), findsOneWidget);
      expect(find.text('This is the first time your account has been used on this iPhone 14. Confirm it’s you before money can move from here.'), findsOneWidget);
      final facts = find.byKey(const Key('new-device-facts'));
      expect(find.descendant(of: facts, matching: find.text('Device')), findsOneWidget);
      expect(find.descendant(of: facts, matching: find.text('iPhone 14')), findsOneWidget);
      expect(find.descendant(of: facts, matching: find.text('Time')), findsOneWidget);
      expect(find.descendant(of: facts, matching: find.textContaining('Today, ')), findsOneWidget);
      expect(find.text('Place'), findsNothing);
      expect(
        find.text('Until you confirm, paying and changing a bank on this phone ask for your password. Releases always need it. You can remove a device any time in Signed-in devices.'),
        findsOneWidget,
      );
      expect(find.text('Yes, secure this phone'), findsOneWidget);
      expect(find.text('This isn’t me'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a device with no name is "this phone"', (tester) async {
      await pumpScreen(tester, NewDeviceScreen(device: _Device('this', null, confirmed: false)), overrides: _app(_Devices([])), extraRoutes: _pages);
      expect(find.text('This is the first time your account has been used on this phone. Confirm it’s you before money can move from here.'), findsOneWidget);
      expect(find.text('Device'), findsNothing);
      expect(find.text('Time'), findsOneWidget);
    });

    /// A page with one button that runs the check Home runs.
    Widget home() => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Column(children: [
              TextButton(onPressed: () => askAboutNewDevice(context, ref), child: const Text('open Home')),
              Text('asks before money: ${ref.watch(askBeforeMoneyProvider).value}'),
            ]),
          ),
        );

    testWidgets('a new phone is asked once, and money moves ask for the password until it is confirmed', (tester) async {
      final service = _Devices([_iphone(confirmed: false), _tecno()]);
      await pumpScreen(tester, home(), overrides: _app(service), extraRoutes: _pages);
      expect(find.text('asks before money: false'), findsOneWidget);
      await tester.tap(find.text('open Home'));
      await tester.pumpAndSettle();
      expect(find.text('Is this your phone?'), findsOneWidget);

      // Leaving the page without answering: the phone stays unconfirmed and keeps asking before money moves.
      Navigator.of(tester.element(find.text('Is this your phone?'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Is this your phone?'), findsNothing);
      expect(find.text('asks before money: true'), findsOneWidget);
      // Coming back to Home in the same session does not ask again.
      await tester.tap(find.text('open Home'));
      await tester.pumpAndSettle();
      expect(find.text('Is this your phone?'), findsNothing);
      expect(service.confirmedThisPhone, 0);
    });

    testWidgets('"Yes, secure this phone" confirms it and lifts the hold', (tester) async {
      final service = _Devices([_iphone(confirmed: false), _tecno()]);
      await pumpScreen(tester, home(), overrides: _app(service), extraRoutes: _pages);
      await tester.tap(find.text('open Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new-device-yes')));
      await tester.pumpAndSettle();
      expect(service.confirmedThisPhone, 1);
      expect(find.text('Is this your phone?'), findsNothing);
      expect(find.text('asks before money: false'), findsOneWidget);
    });

    testWidgets('"This isn’t me" signs this phone out and goes to log in', (tester) async {
      final service = _Devices([_iphone(confirmed: false), _tecno()]);
      await pumpScreen(tester, home(), overrides: _app(service), extraRoutes: _pages);
      await tester.tap(find.text('open Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new-device-no')));
      await tester.pumpAndSettle();
      expect(service.leftThisPhone, 1);
      expect(service.confirmedThisPhone, 0);
      expect(find.text('log in page'), findsOneWidget);
    });

    testWidgets('a phone confirmed elsewhere has a leftover hold lifted, and is not asked', (tester) async {
      FlutterSecureStorage.setMockInitialValues({'cleer.money.newDevice': 'true'});
      final service = _Devices([_iphone(), _tecno()]);
      await pumpScreen(tester, home(), overrides: _app(service), extraRoutes: _pages);
      expect(find.text('asks before money: true'), findsOneWidget);
      await tester.tap(find.text('open Home'));
      await tester.pumpAndSettle();
      expect(find.text('Is this your phone?'), findsNothing);
      expect(find.text('asks before money: false'), findsOneWidget);
    });

    testWidgets('the new-phone hold does not touch the person’s own shared-phone switch', (tester) async {
      FlutterSecureStorage.setMockInitialValues({'cleer.money.askAgain': 'true', 'cleer.money.newDevice': 'true'});
      final service = _Devices([_iphone(), _tecno()]);
      await pumpScreen(tester, home(), overrides: _app(service), extraRoutes: _pages);
      await tester.tap(find.text('open Home'));
      await tester.pumpAndSettle();
      // The hold is lifted, and the phone still asks because its owner set it to.
      expect(find.text('asks before money: true'), findsOneWidget);
    });
  });
}
