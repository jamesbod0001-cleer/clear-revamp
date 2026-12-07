import 'package:cleer_api/src/services/network/network_service_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:internet_connection_checker_plus/internet_connection_checker_plus.dart';

void main() {
  test('offline is never decided by a single host', () {
    expect(connectivityCheckHosts.length, greaterThanOrEqualTo(2));
    expect(connectivityCheckHosts.map((u) => u.host).toSet().length, connectivityCheckHosts.length);
    expect(connectivityCheckHosts.every((u) => u.scheme == 'https'), isTrue);
  });

  test('one unreachable host does not mark the app offline', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final configured = container.read(internetConnectionProvider);
    final connection = InternetConnection.createInstance(
      useDefaultOptions: false,
      customCheckOptions: [for (final host in connectivityCheckHosts) InternetCheckOption(uri: host)],
      customConnectivityCheck: (option) async => InternetCheckResult(
        option: option,
        isSuccess: option.uri != connectivityCheckHosts.first,
      ),
    );
    addTearDown(connection.dispose);
    expect(configured.enableStrictCheck, isFalse);
    expect(await connection.hasInternetAccess, isTrue);
  });
}
