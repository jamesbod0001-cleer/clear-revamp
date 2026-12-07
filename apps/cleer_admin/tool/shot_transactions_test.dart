import 'package:cleer_admin/ui/pages/transactions_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

void main() {
  testWidgets('transactions list', (tester) => shoot(tester, () => const TransactionsPage(), (view, params) => switch (view) {
        'transactions' => [
            {'id': 'a1', 'code': 'CL-7Q2M4X', 'description': 'iPhone 13 Pro, 256GB, used', 'amount': 485000, 'status': 'PROCESSING_RELEASE', 'category': 'Goods', 'deliveryMethod': 'COURIER', 'autoReleaseBlocked': false, 'createdAt': '2026-11-29T09:12:00Z'},
            {'id': 'a2', 'code': 'CL-3HT9KD', 'description': 'Wedding photography, 12 December', 'amount': 250000, 'status': 'FUNDED', 'category': 'Services', 'deliveryMethod': null, 'autoReleaseBlocked': false, 'createdAt': '2026-11-28T16:40:00Z'},
            {'id': 'a3', 'code': 'CL-9PLW2A', 'description': 'Two bags of rice sent from Kano to Lagos by bus', 'amount': 148000, 'status': 'IN_PROGRESS', 'category': 'Goods', 'deliveryMethod': 'BUS', 'autoReleaseBlocked': true, 'createdAt': '2026-11-28T11:05:00Z'},
            {'id': 'a4', 'code': 'CL-5XN8RB', 'description': 'Logo and brand pack', 'amount': 60000, 'status': 'AWAITING_RECIPIENT', 'category': 'Services', 'deliveryMethod': 'DIGITAL', 'createdAt': '2026-11-27T18:22:00Z'},
            {'id': 'a5', 'code': 'CL-2DKE7V', 'description': 'Samsung 55-inch TV', 'amount': 720000, 'status': 'DISPUTED', 'category': 'Goods', 'deliveryMethod': 'RIDER', 'autoReleaseBlocked': true, 'createdAt': '2026-11-26T08:30:00Z'},
            {'id': 'a6', 'code': 'CL-8MVA1C', 'description': 'Ankara fabric, 12 yards', 'amount': 36000, 'status': 'RELEASED', 'category': 'Goods', 'deliveryMethod': 'MEETUP', 'createdAt': '2026-11-25T13:15:00Z'},
            {'id': 'a7', 'code': 'CL-4GZT6N', 'description': 'Generator repair', 'amount': 45000, 'status': 'AWAITING_FUNDING', 'category': 'Services', 'createdAt': '2026-11-24T10:00:00Z'},
            {'id': 'a8', 'code': 'CL-6BQY3F', 'description': 'Office chairs x 6', 'amount': 210000, 'status': 'CANCELLED', 'category': 'Goods', 'deliveryMethod': 'COURIER', 'createdAt': '2026-11-22T15:48:00Z'},
            {'id': 'a9', 'code': 'CL-1RJU5H', 'description': 'Laptop, HP EliteBook', 'amount': 390000, 'status': 'READY_FOR_RELEASE', 'category': 'Goods', 'deliveryMethod': 'COURIER', 'createdAt': '2026-11-21T09:02:00Z'},
          ],
        _ => null,
      }));
}
