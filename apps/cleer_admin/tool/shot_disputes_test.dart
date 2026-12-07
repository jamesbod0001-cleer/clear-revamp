import 'package:cleer_admin/ui/pages/disputes_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data. Times are relative to now so deadlines read true.
String _at(Duration ago) => DateTime.now().toUtc().subtract(ago).toIso8601String();

void main() {
  testWidgets('disputes', (tester) => shoot(tester, () => DisputesPage(), (view, params) => switch (view) {
        'disputes' => switch (params['status']) {
            'OPEN' => [
                {'id': 'd1', 'agreementId': 'a1', 'reason': 'Item not as described', 'status': 'OPEN', 'stage': 'AWAITING_RESPONSE', 'priority': 'NORMAL', 'isLateClaim': false, 'respondBy': _at(const Duration(hours: -30)), 'assigneeName': null, 'createdAt': _at(const Duration(hours: 18))},
                {'id': 'd2', 'agreementId': 'a2', 'reason': 'Item never arrived', 'status': 'OPEN', 'stage': 'AWAITING_RESPONSE', 'priority': 'HIGH', 'isLateClaim': false, 'respondBy': _at(const Duration(hours: 5)), 'assigneeName': 'Ada Obi', 'createdAt': _at(const Duration(hours: 53))},
                {'id': 'd3', 'agreementId': 'a3', 'reason': 'booking_no_show', 'status': 'OPEN', 'stage': 'AWAITING_INFO', 'priority': 'NORMAL', 'isLateClaim': true, 'respondBy': _at(const Duration(hours: -12)), 'assigneeName': 'Tunde Bello', 'createdAt': _at(const Duration(hours: 36))},
              ],
            'UNDER_REVIEW' => [
                {'id': 'd4', 'agreementId': 'a4', 'reason': 'Wrong size sent', 'status': 'UNDER_REVIEW', 'stage': 'IN_REVIEW', 'priority': 'NORMAL', 'isLateClaim': false, 'respondBy': _at(const Duration(hours: 20)), 'assigneeName': 'Ada Obi', 'createdAt': _at(const Duration(days: 3))},
              ],
            _ => <Map<String, dynamic>>[],
          },
        _ => null,
      }));
}
