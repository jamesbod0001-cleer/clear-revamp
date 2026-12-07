import 'package:cleer_admin/ui/pages/exceptions_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data.
void main() {
  testWidgets('exceptions', (tester) => shoot(tester, () => ExceptionsPage(), (view, params) => switch (view) {
        'exceptions' => switch (params['status']) {
            'OPEN' => [
              {'id': 'e2', 'kind': 'SILENT_BUYER', 'severity': 'MEDIUM', 'status': 'OPEN', 'userId': 'usr-2', 'agreementId': 'agr-2', 'summary': 'Delivered 3 days ago. The buyer has not confirmed or raised a problem.', 'suggestedAction': 'Call the buyer, then release if the delivery proof is consistent.', 'createdAt': '2026-11-30T08:02:00Z'},
              {'id': 'e1', 'kind': 'PAYOUT_FAILED', 'severity': 'HIGH', 'status': 'OPEN', 'userId': 'usr-1', 'agreementId': 'agr-1', 'summary': 'Payout of ₦185,000 to the seller was returned by the bank.', 'suggestedAction': 'Check the account name, then retry the payout.', 'createdAt': '2026-11-30T12:40:00Z'},
              {'id': 'e3', 'kind': 'SUSPICIOUS_LINK', 'severity': 'LOW', 'status': 'OPEN', 'userId': 'usr-3', 'agreementId': null, 'summary': 'A link to a look-alike payment site was sent in chat.', 'suggestedAction': null, 'createdAt': '2026-11-29T19:15:00Z'},
            ],
            'RESOLVED' => [
              {'id': 'e9', 'kind': 'NAME_MISMATCH', 'severity': 'MEDIUM', 'status': 'RESOLVED', 'userId': 'usr-9', 'summary': 'ID name is “Oluwaseun” but the account says “Seun”.', 'resolution': 'Same person, short form of the name. Approved in ID checks.', 'createdAt': '2026-11-28T10:00:00Z'},
            ],
            _ => [],
          },
        _ => null,
      }));
}
