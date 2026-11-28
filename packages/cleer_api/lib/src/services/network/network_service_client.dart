import 'package:internet_connection_checker_plus/internet_connection_checker_plus.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'network_service_client.g.dart';

@Riverpod(keepAlive: true)
InternetConnection internetConnection(Ref ref) {
  // The package default pings four hosts every 10 seconds (~24 requests a minute). One small HEAD request
  // every 30 seconds is enough to show the offline banner and costs customers far less data.
  final connection = InternetConnection.createInstance(
    checkInterval: const Duration(seconds: 30),
    useDefaultOptions: false,
    customCheckOptions: [InternetCheckOption(uri: Uri.parse('https://one.one.one.one'))],
  );
  ref.onDispose(connection.dispose);
  return connection;
}

@Riverpod(keepAlive: true)
NetworkServiceClient networkServiceClient(Ref ref) => NetworkServiceClient(
  internetConnection: ref.watch(internetConnectionProvider),
);

class NetworkServiceClient {
  final InternetConnection _internetConnection;

  NetworkServiceClient({required InternetConnection internetConnection})
    : _internetConnection = internetConnection;

  Future<bool> get isConnected => _internetConnection.hasInternetAccess;

  Stream<InternetStatus> get onStatusChange =>
      _internetConnection.onStatusChange;
}
