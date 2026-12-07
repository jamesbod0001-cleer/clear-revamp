import 'package:cleer_admin/ui/pages/cancellations_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

void main() {
  testWidgets('cancellations', (tester) => shoot(tester, () => const CancellationsPage(), (view, params) => switch (view) {
        'cancellations' => {
            'review': [
              {
                'id': 'a5', 'code': 'CL-2DKE7V', 'amount': 720000, 'description': 'Samsung 55-inch TV', 'status': 'FUNDED', 'reason': 'Seller says the TV is no longer in stock and we both agreed to cancel.',
                'requestedAt': '2026-11-30T08:42:00Z', 'requestedBy': 'BUYER', 'buyer': {'id': 'u1', 'name': 'Chidi O.'}, 'seller': {'id': 'u2', 'name': 'Halima B.'},
                'paid': 734400, 'paidWith': 'BANK_TRANSFER', 'minutesFundedToRequest': 38, 'chatCount': 0,
              },
              {
                'id': 'a9', 'code': 'CL-1RJU5H', 'amount': 90000, 'description': 'Laptop bag and charger', 'status': 'IN_PROGRESS', 'reason': 'Wrong colour, seller agreed to take it back.',
                'requestedAt': '2026-11-29T17:05:00Z', 'requestedBy': 'SELLER', 'buyer': {'id': 'u3', 'name': 'Bisi K.'}, 'seller': {'id': 'u4', 'name': 'Emeka N.'},
                'paid': 91800, 'paidWith': 'CARD', 'minutesFundedToRequest': 2890, 'chatCount': 14,
              },
            ],
            'recent': [
              {'id': 'a8', 'code': 'CL-6BQY3F', 'amount': 210000, 'reason': 'SELLER_NO_DELIVERY', 'cancelledAt': '2026-11-28T15:48:00Z'},
              {'id': 'b1', 'code': 'CL-8KWP2S', 'amount': 54000, 'reason': 'MUTUAL', 'cancelledAt': '2026-11-27T11:20:00Z'},
              {'id': 'b2', 'code': 'CL-3VNC9E', 'amount': 18500, 'reason': 'PAY_EXPIRED', 'cancelledAt': '2026-11-25T09:00:00Z'},
              {'id': 'b3', 'code': 'CL-7TRL4J', 'amount': 132000, 'reason': 'SELLER_DECLINED', 'cancelledAt': '2026-11-22T19:31:00Z'},
              {'id': 'b4', 'code': 'CL-5HXD1M', 'amount': 67000, 'reason': 'DISPUTE_BUYER', 'cancelledAt': '2026-11-19T14:02:00Z'},
            ],
            'feeRecoveries': {
              'open': 2, 'openAmount': 5540,
              'items': [
                {'id': 'f1', 'sellerId': 'u9', 'agreementId': 'a8', 'amount': 4200, 'reason': 'SELLER_NO_DELIVERY', 'createdAt': '2026-11-28T15:48:00Z'},
                {'id': 'f2', 'sellerId': 'u8', 'agreementId': 'b4', 'amount': 1340, 'reason': 'DISPUTE_BUYER', 'createdAt': '2026-11-19T14:02:00Z'},
              ],
            },
          },
        _ => null,
      }));
}
