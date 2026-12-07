import 'package:internet_connection_checker_plus/internet_connection_checker_plus.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'network_service_client.g.dart';

/// Run by two unrelated companies. The app is offline only when both fail, so a network that blocks or slows
/// one of them cannot lock a customer out of actions that need a connection.
final connectivityCheckHosts = List<Uri>.unmodifiable([
  Uri.parse('https://one.one.one.one'),
  Uri.parse('https://ajax.googleapis.com/ajax/libs/jquery/3.7.1/jquery.min.js'),
]);

@Riverpod(keepAlive: true)
InternetConnection internetConnection(Ref ref) {
  // The package default pings four hosts every 10 seconds (~24 requests a minute). Two small HEAD requests
  // every 30 seconds are enough to show the offline banner and cost customers far less data.
  final connection = InternetConnection.createInstance(
    checkInterval: const Duration(seconds: 30),
    useDefaultOptions: false,
    customCheckOptions: [for (final host in connectivityCheckHosts) InternetCheckOption(uri: host)],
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
