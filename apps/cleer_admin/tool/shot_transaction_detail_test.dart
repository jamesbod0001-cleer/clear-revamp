import 'package:cleer_admin/ui/pages/transactions_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

void main() {
  testWidgets('transaction detail', (tester) => shoot(tester, () => const TransactionDetailPage(id: 'a1'), (view, params) => switch (view) {
        'transaction' => {
            'agreement': {
              'id': 'a1', 'shortCode': 'CL-7Q2M4X', 'description': 'iPhone 13 Pro, 256GB, used', 'amount': 485000, 'status': 'PROCESSING_RELEASE', 'category': 'Goods', 'deliveryMethod': 'COURIER',
              'createdAt': '2026-11-26T09:12:00Z', 'fundedAt': '2026-11-26T10:03:00Z', 'releaseEligibleAt': '2026-11-29T10:03:00Z',
              'autoReleaseBlocked': true, 'autoReleaseBlockReason': 'RISK_REVIEW', 'payoutHold': true, 'payoutHoldReason': 'NAME_MISMATCH',
              'statusReason': null, 'activeShipmentId': 's1', 'senderId': 'u-buyer', 'recipientId': 'u-seller',
            },
            'buyer': {'id': 'u-buyer', 'name': 'Tunde A.', 'phone': '+234 *** *** 4412', 'tier': 'NIN', 'trust': 82, 'status': 'ACTIVE', 'lifetimeVolume': 1260000},
            'seller': {'id': 'u-seller', 'name': 'Ngozi E.', 'phone': '+234 *** *** 9087', 'tier': 'BUSINESS', 'trust': 74, 'status': 'ACTIVE', 'lifetimeVolume': 8450000},
            'payoutHeld': {'accounts': [{'bank': 'GTBank', 'bankCode': '058', 'last4': '4471', 'current': true}, {'bank': 'Access Bank', 'bankCode': '044', 'last4': '2210', 'current': false}]},
            'payoutNameCheck': {'bankName': 'NGOZI EZE-OKAFOR', 'bank': 'GTBank', 'accountLast4': '4471', 'verifiedName': params['reveal'] == true ? 'Ngozi Eze Okafor' : null},
            'history': [
              {'context': 'CORE_STATUS', 'oldStatus': null, 'newStatus': 'AWAITING_RECIPIENT', 'changedBy': 'u-buyer', 'createdAt': '2026-11-26T09:12:00Z'},
              {'context': 'CORE_STATUS', 'oldStatus': 'AWAITING_RECIPIENT', 'newStatus': 'AWAITING_FUNDING', 'changedBy': 'u-seller', 'createdAt': '2026-11-26T09:40:00Z'},
              {'context': 'CORE_STATUS', 'oldStatus': 'AWAITING_FUNDING', 'newStatus': 'FUNDED', 'changedBy': 'u-buyer', 'createdAt': '2026-11-26T10:03:00Z'},
              {'context': 'CORE_STATUS', 'oldStatus': 'FUNDED', 'newStatus': 'IN_PROGRESS', 'changedBy': 'u-seller', 'createdAt': '2026-11-26T12:30:00Z'},
              {'context': 'DELIVERY_STATUS', 'oldStatus': 'PICKED_UP', 'newStatus': 'IN_TRANSIT', 'changedBy': 'DELIVERY_BOOKING', 'createdAt': '2026-11-27T08:10:00Z'},
              {'context': 'CORE_STATUS', 'oldStatus': 'IN_PROGRESS', 'newStatus': 'READY_FOR_RELEASE', 'changedBy': 'u-buyer', 'createdAt': '2026-11-28T14:20:00Z'},
              {'context': 'CORE_STATUS', 'oldStatus': 'READY_FOR_RELEASE', 'newStatus': 'PROCESSING_RELEASE', 'changedBy': 'SYSTEM:PAYOUT_SWEEPER', 'createdAt': '2026-11-29T10:05:00Z'},
            ],
            'chat': [
              {'senderId': 'u-buyer', 'body': 'Hello, is the phone still available? Any scratches?', 'createdAt': '2026-11-26T09:20:00Z'},
              {'senderId': 'u-seller', 'body': 'Yes it is. No scratches, battery health is 89%. I will send it by courier tomorrow morning.', 'createdAt': '2026-11-26T09:31:00Z'},
              {'senderId': 'u-seller', 'body': null, 'createdAt': '2026-11-26T12:28:00Z'},
              {'senderId': 'u-seller', 'body': 'You can also pay me directly to my Opay to make it faster', 'flagged': true, 'flagReason': 'OFF_PLATFORM_PAYMENT', 'createdAt': '2026-11-26T12:35:00Z'},
              {'senderId': 'u-buyer', 'body': 'Received, thank you. Everything works.', 'createdAt': '2026-11-28T14:18:00Z'},
            ],
          },
        _ => null,
      }));
}
