import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:cleer/domain/services/device_management_service.dart';
import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/ui/delivery/widgets/live_delivery_map.dart';
import 'package:cleer/ui/profile/account_security/widgets/signed_in_devices_screen.dart';
import 'package:cleer/ui/home/home/widgets/setup_checklist_card.dart' show pushPermissionAskerProvider;
import 'package:cleer/ui/profile/manage_notifications/widgets/manage_notifications_screen.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'screenshots/harness.dart';

class FakeDevices extends DeviceManagementService {
  bool fail = false;
  int loads = 0, forgotten = 0;
  @override Future<DeviceInventory> load() async {
    loads++;
    if (fail) throw StateError('Inventory unavailable');
    return DeviceInventory([const CognitoDevice(id: 'device', name: 'My phone'), if (forgotten == 0) const CognitoDevice(id: 'old', name: 'Old phone')], 'device');
  }
  @override Future<void> forget(AuthDevice device) async { forgotten++; }
}
/// What the service gives when the sign-in service holds no key for this device: the list, and no "current" id.
class _NoCurrentDevice extends DeviceManagementService {
  @override Future<DeviceInventory> load() async => const DeviceInventory([CognitoDevice(id: 'tecno', name: 'Tecno Camon 20')], null);
}
void main() {
  test('map rejects missing, nonfinite and out-of-range coordinates', () {
    expect(validMapCoordinates(0, 0), isTrue);
    for (final point in [[null, 0.0], [double.nan, 0.0], [91.0, 0.0], [0.0, 181.0], [double.infinity, 0.0]]) {
      expect(validMapCoordinates(point[0], point[1]), isFalse);
    }
  });
  test('map credits are split into one linked credit per source', () {
    final credits = mapAttributions('© Stadia Maps © OpenMapTiles © OpenStreetMap');
    expect(credits.map((c) => c.label), ['© Stadia Maps', '© OpenMapTiles', '© OpenStreetMap']);
    expect(credits.map((c) => c.link.toString()), ['https://stadiamaps.com/attribution/', 'https://openmaptiles.org/', 'https://www.openstreetmap.org/copyright']);
    final fallback = mapAttributions('OpenStreetMap contributors').single;
    expect(fallback.label, 'OpenStreetMap contributors');
    expect(fallback.link.toString(), 'https://www.openstreetmap.org/copyright');
  });
  testWidgets('map never loads tiles or fabricates a position without a GPS fix', (tester) async {
    await pumpScreen(tester, const Scaffold(body: LiveDeliveryMap(shipment: Shipment(id: 's', agreementId: 'a', method: DeliveryMethod.rider, status: ShipmentStatus.inTransit), events: [])));
    expect(find.byType(FlutterMap), findsNothing);
    expect(find.byType(TextButton), findsNothing);
  });
  testWidgets('notification channels unavailable from the backend cannot be enabled', (tester) async {
    await pumpScreen(tester, const ManageNotificationsScreen(), overrides: [notificationSettingsProvider.overrideWith((ref) async => const NotificationSettings({'push': true, 'email': false, 'sms': false}, {'push': true, 'email': false, 'sms': false}))]);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-push'))).onChanged, isNotNull);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-email'))).onChanged, isNull);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-sms'))).value, isFalse);
  });
  testWidgets('turning push on asks the phone first; if the phone blocks alerts the switch stays off and says why', (tester) async {
    var asked = 0;
    await pumpScreen(tester, const ManageNotificationsScreen(), overrides: [
      notificationSettingsProvider.overrideWith((ref) async => const NotificationSettings({'push': false, 'email': false, 'sms': false}, {'push': true, 'email': false, 'sms': false})),
      pushPermissionAskerProvider.overrideWithValue(() async { asked++; return false; }),
    ]);
    await tester.tap(find.byKey(const ValueKey('notification-push')));
    await tester.pumpAndSettle();
    expect(asked, 1);
    expect(find.textContaining('Your phone is blocking Cleer’s alerts'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-push'))).value, isFalse);
  });
  testWidgets('the devices list still shows when this device has no key of its own', (tester) async {
    final service = _NoCurrentDevice();
    await pumpScreen(tester, const SignedInDevicesScreen(), overrides: [deviceManagementServiceProvider.overrideWithValue(service)]);
    expect(find.text('Tecno Camon 20'), findsOneWidget);
    expect(find.text('This phone'), findsNothing);
  });
  testWidgets('signing out a listed device refreshes its inventory and leaves it marked', (tester) async {
    final service = FakeDevices();
    await pumpScreen(tester, const SignedInDevicesScreen(), overrides: [deviceManagementServiceProvider.overrideWithValue(service)]);
    expect(find.text('My phone'), findsOneWidget);
    expect(find.text('Old phone'), findsOneWidget);
    await tester.tap(find.byKey(const Key('device-sign-out-old'))); await tester.pumpAndSettle();
    expect(service.forgotten, 1);
    expect(find.text('Signed out'), findsOneWidget);
    expect(service.loads, greaterThan(1));
  });
  testWidgets('device inventory failure offers retry instead of a false empty list', (tester) async {
    final service = FakeDevices()..fail = true;
    await pumpScreen(tester, const SignedInDevicesScreen(), overrides: [deviceManagementServiceProvider.overrideWithValue(service)]);
    expect(find.text('Try again'), findsOneWidget);
    service.fail = false;
    await tester.tap(find.text('Try again')); await tester.pumpAndSettle();
    expect(find.text('My phone'), findsOneWidget);
  });
}
