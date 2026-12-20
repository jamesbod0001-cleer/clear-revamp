import 'package:cleer/domain/use_cases/push/push_notification_use_case.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The testing backend has no push, so the phone app never adds Amplify's push plugin (amplify_setup.dart). Every
/// Push call then throws a PluginError. The push use case used to throw it while being built, which failed MainApp's
/// build: the TestFlight app opened to a blank screen. Here, as on that phone, no push plugin was added.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        secureStorageServiceProvider.overrideWithValue(
          SecureStorageService(const FlutterSecureStorage()),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('builds without throwing when the backend has no push', () {
    final c = container();
    expect(() => c.read(pushNotificationUseCaseProvider), returnsNormally);
  });

  test('reports push as off, asks nothing and shows no nudge', () async {
    final c = container();
    final push = c.read(pushNotificationUseCaseProvider.notifier);
    expect(await push.getPermissionStatus(), PushNotificationPermissionStatus.denied);
    await push.requestPermissions();
    expect(await push.shouldShowNudge(), isFalse);
  });
}
