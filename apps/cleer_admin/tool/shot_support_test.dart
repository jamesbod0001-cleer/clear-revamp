import 'package:cleer_admin/ui/pages/support_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data. Times are relative to now so "waiting 3 h" reads true.
String _ago(Duration d) => DateTime.now().toUtc().subtract(d).toIso8601String();

void main() {
  testWidgets('support inbox', (tester) => shoot(tester, () => const SupportPage(), (view, params) => switch (view) {
        'support' => switch (params['status']) {
            'WAITING_HUMAN' => [
                {'id': 't1', 'channel': 'IN_APP', 'status': 'WAITING_HUMAN', 'subject': 'Seller has not sent my phone after 4 days', 'assignedAdminName': null, 'updatedAt': _ago(const Duration(hours: 3, minutes: 10)), 'createdAt': _ago(const Duration(hours: 4))},
                {'id': 't2', 'channel': 'IN_APP', 'status': 'WAITING_HUMAN', 'subject': 'My payout went to the wrong bank account', 'assignedAdminName': null, 'updatedAt': _ago(const Duration(minutes: 42)), 'createdAt': _ago(const Duration(minutes: 50))},
                {'id': 't3', 'channel': 'IN_APP', 'status': 'WAITING_HUMAN', 'subject': 'How do I cancel a deal before paying?', 'assignedAdminName': null, 'updatedAt': _ago(const Duration(minutes: 6)), 'createdAt': _ago(const Duration(minutes: 9))},
              ],
            'HUMAN' => [
                {'id': 't4', 'channel': 'IN_APP', 'status': 'HUMAN', 'subject': 'Refund has not reached my card', 'assignedAdminName': 'Ada Obi', 'updatedAt': _ago(const Duration(minutes: 20)), 'createdAt': _ago(const Duration(hours: 2))},
                {'id': 't5', 'channel': 'IN_APP', 'status': 'HUMAN', 'subject': 'ID check keeps failing', 'assignedAdminName': 'Tunde Bello', 'updatedAt': _ago(const Duration(hours: 1, minutes: 5)), 'createdAt': _ago(const Duration(hours: 5))},
              ],
            _ => <Map<String, dynamic>>[],
          },
        'listingQuestions' => [
            {'id': 'q1', 'listingTitle': 'iPhone 13, 128GB, used', 'sellerId': 's1', 'question': 'Is the battery health above 85%?', 'answer': 'Yes, it is 89%.', 'hidden': false, 'createdAt': _ago(const Duration(hours: 5))},
            {'id': 'q2', 'listingTitle': 'Ankara dress, size 12', 'sellerId': 's2', 'question': 'Send me your number, let us deal outside the app', 'answer': null, 'hidden': true, 'createdAt': _ago(const Duration(hours: 9))},
            {'id': 'q3', 'listingTitle': 'Generator 2.5kVA', 'sellerId': 's3', 'question': 'Can you deliver to Ibadan?', 'answer': null, 'hidden': false, 'createdAt': _ago(const Duration(days: 1))},
          ],
        'scamReports' => [
            {'id': 'r1', 'subject': '•••••••4821', 'type': 'PHONE', 'note': 'Asked me to pay outside Cleer, then blocked me.', 'reporterId': 'u1', 'reportedUserId': 'u9', 'removed': false, 'createdAt': _ago(const Duration(hours: 2))},
            {'id': 'r2', 'subject': '•••••••7730', 'type': 'PHONE', 'note': null, 'reporterId': 'u2', 'reportedUserId': null, 'removed': true, 'createdAt': _ago(const Duration(days: 2))},
          ],
        _ => null,
      }));
}
