import 'package:cleer_admin/ui/pages/deliveries_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data: a courier delivery with extra bills recorded against it.
String _ago(int hours) => DateTime.now().toUtc().subtract(Duration(hours: hours)).toIso8601String();

void main() {
  testWidgets('courier delivery with charges', (tester) => shoot(tester, () => const ShipmentDetailPage(id: 's5'), (view, params) => switch (view) {
        'shipment' => {
            'shipment': {
              'id': 's5', 'agreementId': 'a5', 'method': 'COURIER', 'kind': 'COURIER_BOOKED', 'courierName': 'Fez Delivery', 'status': 'IN_TRANSIT', 'provider': 'fez', 'providerRef': 'FZ-88213',
              'deliveredAt': null, 'confirmedAt': null, 'lastLocationAt': _ago(3), 'createdAt': _ago(30),
            },
            'events': [
              {'type': 'BOOKED', 'source': 'COURIER_API', 'occurredAt': _ago(30), 'note': 'Fez Delivery · FZ-88213', 'mediaKeys': [], 'hash': '9f2c41aa77'},
              {'type': 'PICKED_UP', 'source': 'COURIER_API', 'occurredAt': _ago(26), 'note': null, 'mediaKeys': [], 'hash': '4be07d1203'},
              {'type': 'IN_TRANSIT', 'source': 'COURIER_API', 'occurredAt': _ago(3), 'note': 'Second attempt booked for tomorrow', 'mediaKeys': [], 'hash': 'c81d3e9950'},
            ],
            'chain': {'ok': true},
            'charges': {
              'buyerPaidDelivery': 2500, 'buyerTotal': 1200, 'buyerTaken': 0,
              'seller': [
                {'kind': 'REWEIGH', 'amount': 800, 'status': 'OPEN', 'at': _ago(20)},
                {'kind': 'WASTED_TRIP', 'amount': 1500, 'status': 'RECOVERED', 'at': _ago(28)},
              ],
            },
          },
        _ => null,
      }));
}
