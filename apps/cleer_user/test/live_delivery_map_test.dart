import 'package:cleer/ui/delivery/widgets/live_delivery_map.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter_test/flutter_test.dart';

DeliveryEvent _event(String id, String type, String source, int minute, {double? lat, double? lng}) =>
    DeliveryEvent(id: id, type: type, source: source, occurredAt: DateTime.utc(2026, 12, 1, 10, minute), lat: lat, lng: lng);

void main() {
  test('the delivery map only uses positions the rider or courier reported', () {
    final events = [
      _event('1', 'PACKING_PHOTO', 'SELLER_APP', 0, lat: 6.61, lng: 3.35),
      _event('4', 'LOCATION', 'RIDER_WEB', 20, lat: 6.52, lng: 3.38),
      _event('2', 'LOCATION', 'RIDER_WEB', 10, lat: 6.50, lng: 3.40),
      _event('3', 'NOT_ARRIVED', 'BUYER_APP', 15, lat: 6.43, lng: 3.42),
      _event('5', 'OUT_FOR_DELIVERY', 'COURIER_API', 30, lat: 6.45, lng: 3.39),
      _event('6', 'PICKED_UP', 'RIDER_SMS', 5),
      _event('7', 'LOCATION', 'RIDER_WEB', 40, lat: 200, lng: 3),
    ];
    expect(carrierLocationEvents(events).map((e) => e.id), ['2', '4', '5']);
  });

  test('a delivery with only the buyer’s and seller’s own positions has no delivery location', () {
    final events = [
      _event('1', 'PACKING_PHOTO', 'SELLER_APP', 0, lat: 6.61, lng: 3.35),
      _event('2', 'NOT_ARRIVED', 'BUYER_APP', 15, lat: 6.43, lng: 3.42),
      _event('3', 'BUYER_CONFIRMED', 'BUYER_APP', 30, lat: 6.43, lng: 3.42),
    ];
    expect(carrierLocationEvents(events), isEmpty);
  });
}
