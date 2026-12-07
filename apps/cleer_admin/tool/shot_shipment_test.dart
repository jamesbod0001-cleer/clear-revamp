import 'package:cleer_admin/ui/pages/deliveries_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data.
String _ago(int hours) => DateTime.now().toUtc().subtract(Duration(hours: hours)).toIso8601String();

void main() {
  testWidgets('one delivery', (tester) => shoot(tester, () => const ShipmentDetailPage(id: 's4'), (view, params) => switch (view) {
        'shipment' => {
            'shipment': {
              'id': 's4', 'agreementId': 'a4', 'method': 'BUS', 'status': 'ISSUE', 'busCompany': 'Unity Motors', 'waybillNumber': 'WB-20418',
              'originPark': 'Upper Iweka Park, Onitsha', 'destinationPark': 'Jibowu Park, Lagos', 'packingVideoKey': 'deliveries/s4/packing.mp4',
              'deliveredAt': null, 'confirmedAt': null, 'lastLocationAt': _ago(5), 'createdAt': _ago(40),
            },
            'events': [
              {'type': 'BOOKED', 'source': 'SELLER_APP', 'occurredAt': _ago(40), 'note': null, 'mediaKeys': [], 'hash': '9f2c41aa77'},
              {'type': 'PACKING_VIDEO', 'source': 'SELLER_APP', 'occurredAt': _ago(39), 'note': null, 'mediaKeys': ['deliveries/s4/packing.mp4'], 'hash': '4be07d1203'},
              {'type': 'WAYBILL', 'source': 'SELLER_APP', 'occurredAt': _ago(38), 'note': 'Waybill WB-20418', 'mediaKeys': ['deliveries/s4/waybill.jpg'], 'hash': 'c81d3e9950'},
              {'type': 'DEPARTED', 'source': 'SELLER_APP', 'occurredAt': _ago(37), 'lat': 6.14543, 'lng': 6.78845, 'note': null, 'mediaKeys': [], 'hash': '71aa0c4e18'},
              {'type': 'AT_PARK', 'source': 'PARK_OFFICE', 'occurredAt': _ago(12), 'note': 'Received by the Jibowu desk', 'mediaKeys': [], 'hash': 'e3390fb2c6'},
              {'type': 'ISSUE', 'source': 'BUYER_APP', 'occurredAt': _ago(5), 'note': 'The park office says they cannot find my parcel.', 'mediaKeys': [], 'hash': '08d5b7a3f1'},
              {'type': 'ADMIN_NOTE', 'source': 'ADMIN', 'occurredAt': _ago(4), 'note': 'Called the park. They are checking the store room and will call back by 3pm.', 'mediaKeys': [], 'hash': 'b6140e77d2'},
            ],
            'chain': {'ok': true},
          },
        _ => null,
      }));
}
