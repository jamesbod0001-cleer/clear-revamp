import 'package:cleer_admin/ui/pages/deliveries_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data. Dates are relative to now so "gone quiet" shows.
String _ago(int hours) => DateTime.now().toUtc().subtract(Duration(hours: hours)).toIso8601String();

void main() {
  testWidgets('deliveries list', (tester) => shoot(tester, () => DeliveriesPage(), (view, params) => switch (view) {
        'deliveries' => {
            'nonDeliveryDays': [
              {'id': '2026-12-25#*', 'date': '2026-12-25', 'state': '*', 'reason': 'Christmas Day'},
              {'id': '2026-12-26#*', 'date': '2026-12-26', 'state': '*', 'reason': 'Boxing Day'},
              {'id': '2026-12-28#anambra', 'date': '2026-12-28', 'state': 'Anambra', 'reason': 'Sit-at-home: couriers are not collecting'},
            ],
            'BOOKED': [
              {'id': 's1', 'agreementId': 'a1', 'method': 'COURIER', 'status': 'BOOKED', 'provider': 'Swift Parcel', 'lastLocationAt': null, 'hasPackingVideo': false, 'createdAt': _ago(2)},
              {'id': 's2', 'agreementId': 'a2', 'method': 'MEETUP', 'status': 'BOOKED', 'lastLocationAt': null, 'hasPackingVideo': false, 'createdAt': _ago(5)},
            ],
            'PICKED_UP': [
              {'id': 's3', 'agreementId': 'a3', 'method': 'RIDER', 'status': 'PICKED_UP', 'riderName': 'Tunde A.', 'riderPhone': '••••4471', 'lastLocationAt': _ago(1), 'hasPackingVideo': false, 'createdAt': _ago(3)},
            ],
            'IN_TRANSIT': [
              {'id': 's4', 'agreementId': 'a4', 'method': 'BUS', 'status': 'IN_TRANSIT', 'busCompany': 'Unity Motors', 'waybillNumber': 'WB-20418', 'destinationPark': 'Jibowu Park, Lagos', 'lastLocationAt': _ago(31), 'hasPackingVideo': false, 'createdAt': _ago(40)},
              {'id': 's5', 'agreementId': 'a5', 'method': 'COURIER', 'status': 'IN_TRANSIT', 'provider': 'Swift Parcel', 'lastLocationAt': _ago(6), 'hasPackingVideo': false, 'createdAt': _ago(20)},
            ],
            'AT_PARK': [
              {'id': 's6', 'agreementId': 'a6', 'method': 'BUS', 'status': 'AT_PARK', 'busCompany': 'Riverline Transport', 'waybillNumber': 'RL-7732', 'destinationPark': 'Utako Park, Abuja', 'lastLocationAt': _ago(3), 'hasPackingVideo': true, 'createdAt': _ago(28)},
            ],
            'OUT_FOR_DELIVERY': [
              {'id': 's7', 'agreementId': 'a7', 'method': 'RIDER', 'status': 'OUT_FOR_DELIVERY', 'riderName': 'Bola K.', 'riderPhone': '••••9020', 'lastLocationAt': _ago(0), 'hasPackingVideo': false, 'createdAt': _ago(4)},
            ],
            'DELIVERED': [
              {'id': 's8', 'agreementId': 'a8', 'method': 'COURIER', 'status': 'DELIVERED', 'provider': 'Northway Express', 'lastLocationAt': _ago(50), 'hasPackingVideo': false, 'createdAt': _ago(90)},
            ],
            'ISSUE': [
              {'id': 's9', 'agreementId': 'a9', 'method': 'RIDER', 'status': 'ISSUE', 'riderName': 'Musa D.', 'riderPhone': '••••1188', 'lastLocationAt': _ago(7), 'hasPackingVideo': false, 'createdAt': _ago(12)},
            ],
          },
        _ => null,
      }));
}
