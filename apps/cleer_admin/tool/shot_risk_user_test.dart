import 'package:cleer_admin/ui/pages/verification_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data.
void main() {
  testWidgets('account controls for one customer', (tester) => shoot(tester, () => const UserDetailPage(id: 'u-1001'), (view, params) => switch (view) {
        'user' => {
            'user': {'id': 'u-1001', 'name': 'Chidi O.', 'phone': '••••5567', 'tier': 'NIN', 'trust': 72, 'status': 'ACTIVE', 'lifetimeVolume': 1845000},
            'verifications': [
              {'id': 'v1', 'idType': 'NIN', 'ninLast4': '4410', 'status': 'FAILED', 'failureReason': 'FACE_MISMATCH', 'createdAt': '2026-10-02T10:15:00Z'},
              {'id': 'v2', 'idType': 'NIN', 'ninLast4': '4410', 'status': 'VERIFIED', 'failureReason': null, 'createdAt': '2026-10-02T10:31:00Z'},
            ],
            'storefront': {'id': 'st1', 'handle': 'chidi-phones', 'name': 'Chidi Phones', 'status': 'LIVE', 'createdAt': '2026-10-05T09:00:00Z'},
          },
        _ => null,
      }));
}
