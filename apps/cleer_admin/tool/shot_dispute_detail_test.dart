import 'package:cleer_admin/ui/pages/disputes_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data. Times are relative to now so deadlines read true.
String _at(Duration ago) => DateTime.now().toUtc().subtract(ago).toIso8601String();

void main() {
  testWidgets('dispute detail', (tester) => shoot(tester, () => const DisputeDetailPage(id: 'd1'), (view, params) => switch (view) {
        'dispute' => {
            'dispute': {'id': 'd1', 'agreementId': 'a1', 'raisedById': 'buyer1', 'respondentId': 'seller1', 'reason': 'Item not as described', 'description': 'The listing said the iPhone 13 was in good condition. It arrived with a cracked back and the battery dies in two hours.',
              'status': 'UNDER_REVIEW', 'stage': 'IN_REVIEW', 'priority': 'HIGH', 'isLateClaim': false, 'respondBy': _at(const Duration(hours: 6)), 'assigneeName': null, 'createdAt': _at(const Duration(hours: 54))},
            'agreement': {'id': 'a1', 'senderId': 'buyer1', 'recipientId': 'seller1', 'amount': 185000, 'activeShipmentId': 's1'},
            'evidence': [
              {'id': 'e1', 'side': 'BUYER', 'kind': 'PHOTO', 'note': 'Crack on the back glass', 'key': 'disputes/d1/back-crack.jpg', 'createdAt': _at(const Duration(hours: 53))},
              {'id': 'e2', 'side': 'BUYER', 'kind': 'VIDEO', 'note': 'Unboxing video', 'key': 'disputes/d1/unboxing.mp4', 'createdAt': _at(const Duration(hours: 53))},
              {'id': 'e3', 'side': 'SELLER', 'kind': 'NOTE', 'note': 'Phone was fine when I packed it. The courier must have dropped it.', 'key': null, 'createdAt': _at(const Duration(hours: 30))},
            ],
            'messages': [
              {'id': 'm1', 'senderRole': 'BUYER', 'body': 'The phone came cracked. I want my money back.', 'createdAt': _at(const Duration(hours: 54))},
              {'id': 'm2', 'senderRole': 'SELLER', 'body': 'It left my shop in perfect condition. I have a packing video.', 'createdAt': _at(const Duration(hours: 30))},
              {'id': 'm3', 'senderRole': 'ADMIN', 'body': 'Thank you both. Seller, please upload the packing video here.', 'createdAt': _at(const Duration(hours: 28))},
            ],
            'deliveryEvents': [
              {'id': 'v1', 'type': 'PACKING_VIDEO', 'source': 'SELLER_APP', 'occurredAt': _at(const Duration(hours: 80)), 'note': null, 'mediaKeys': ['shipments/s1/packing.mp4'], 'hash': '3fa9c2e1b7d4'},
              {'id': 'v2', 'type': 'PICKED_UP', 'source': 'RIDER_USSD', 'occurredAt': _at(const Duration(hours: 78)), 'lat': 6.45407, 'lng': 3.39467, 'note': 'Collected from the seller', 'mediaKeys': [], 'hash': '9be1407acd22'},
              {'id': 'v3', 'type': 'DELIVERED', 'source': 'RIDER_USSD', 'occurredAt': _at(const Duration(hours: 60)), 'lat': 6.60184, 'lng': 3.35149, 'note': null, 'mediaKeys': ['shipments/s1/handover.jpg'], 'hash': 'c07d55e8910f'},
              {'id': 'v4', 'type': 'ISSUE', 'source': 'BUYER_APP', 'occurredAt': _at(const Duration(hours: 55)), 'note': 'Box was dented on arrival', 'mediaKeys': [], 'hash': '51aa0e3f6b9c'},
            ],
            'chain': {'ok': true},
          },
        'disputeCopilot' => {
            'mode': 'AI',
            'summary': 'The buyer shows a cracked back in photos and an unboxing video. The seller says it was packed undamaged but has not uploaded the packing video.',
            'suggestedDecision': 'HUMAN_REVIEW',
            'missingEvidence': ['The seller’s packing video'],
            'questions': ['Does the unboxing video show the sealed box being opened?'],
            'sourceIds': ['e1', 'e2'],
            'chainOk': true,
          },
        _ => null,
      }));
}
