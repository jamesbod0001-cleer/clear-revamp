import 'package:cleer_admin/ui/pages/verification_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data. The page for one customer's account controls lives in verification_page.dart.
void main() {
  testWidgets('account controls', (tester) => shoot(tester, () => const UserDetailPage(id: 'usr-1'), (view, params) => switch (view) {
        'user' => {
            'user': {'name': 'Halima S.', 'phone': '+234 ••• ••• 4410', 'status': 'ACTIVE', 'tier': 'NIN', 'trust': 78, 'lifetimeVolume': 2450000},
            'storefront': {'id': 'st1', 'handle': 'halima-thrift', 'name': 'Halima Thrift', 'status': 'ACTIVE'},
            'verifications': [
              {'id': 'v1', 'ninLast4': '4821', 'status': 'VERIFIED', 'failureReason': null, 'createdAt': '2026-10-02T10:00:00Z'},
              {'id': 'v0', 'ninLast4': '4821', 'status': 'FAILED', 'failureReason': 'LIVENESS_FAILED', 'createdAt': '2026-10-01T16:20:00Z'},
            ],
          },
        _ => null,
      }));
}
