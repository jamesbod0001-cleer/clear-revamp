import 'dart:async';
import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

class FakeDelivery implements DeliveryRepository {
  bool offline = false;
  int reads = 0;
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async {
    reads++;
    if (offline) return const Failure(DataFailure.unknown(message: 'Connection timed out. Please check your internet.'));
    return Success({'shipment': {'id': 's', 'agreementId': agreementId, 'method': 'RIDER', 'status': 'BOOKED'}, 'events': []});
  }

  @override
  Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
}

void main() {
  testWidgets('a failed background re-read keeps the delivery already on screen', (tester) async {
    final repo = FakeDelivery();
    final changes = StreamController<Map<String, dynamic>>.broadcast();
    final container = ProviderContainer(overrides: [
      deliveryRepositoryProvider.overrideWithValue(repo),
      liveChangesProvider.overrideWith((ref) => changes.stream),
    ]);
    final key = agreementDeliveryProvider('a');
    final sub = container.listen(key, (_, __) {});
    await tester.pump();
    await container.read(key.future);
    expect(container.read(key).value!.shipment!.status, ShipmentStatus.booked);

    repo.offline = true;
    changes.add({'kind': 'Shipment', 'agreementId': 'a'});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(repo.reads, 2);
    expect(container.read(key).hasError, isFalse);
    expect(container.read(key).value!.shipment!.status, ShipmentStatus.booked);

    sub.close();
    container.dispose();
    await changes.close();
  });
}
