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
  String status = 'BOOKED'; bool removed = false; int reads = 0;
  @override Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async {
    reads++;
    return Success({'shipment': removed ? null : {'id': 's', 'agreementId': agreementId, 'method': 'RIDER', 'status': status}, 'events': []});
  }
  @override Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
  @override Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
}
void main() {
  testWidgets('buyer and seller views reread rider/admin changes and clear removed shipments', (tester) async {
    final repo = FakeDelivery(); final changes = StreamController<Map<String, dynamic>>.broadcast();
    final buyer = ProviderContainer(overrides: [deliveryRepositoryProvider.overrideWithValue(repo), liveChangesProvider.overrideWith((ref) => changes.stream)]);
    final seller = ProviderContainer(overrides: [deliveryRepositoryProvider.overrideWithValue(repo), liveChangesProvider.overrideWith((ref) => changes.stream)]);
    final key = agreementDeliveryProvider('a');
    final b = buyer.listen(key, (_, __) {}), s = seller.listen(key, (_, __) {});
    await tester.pump(); await buyer.read(key.future); await seller.read(key.future);
    expect(buyer.read(key).value!.shipment!.status, ShipmentStatus.booked);
    repo.status = 'DELIVERED';
    for (var i = 0; i < 20; i++) { changes.add({'kind': 'Shipment', 'agreementId': 'a'}); }
    await tester.pump(); await tester.pump(const Duration(milliseconds: 1100)); await tester.pump();
    expect(buyer.read(key).value!.shipment!.status, ShipmentStatus.delivered);
    expect(seller.read(key).value!.shipment!.status, ShipmentStatus.delivered);
    expect(repo.reads, 4);
    repo.removed = true; changes.add({'kind': 'Agreement', 'entityId': 'a'});
    await tester.pump(); await tester.pump(const Duration(milliseconds: 1100)); await tester.pump();
    expect(buyer.read(key).value!.shipment, isNull); expect(seller.read(key).value!.shipment, isNull);
    b.close(); s.close(); buyer.dispose(); seller.dispose(); await changes.close();
  });
}
