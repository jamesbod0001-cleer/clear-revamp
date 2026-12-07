import 'package:cleer_admin/ui/pages/access_security_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

void main() {
  testWidgets('access and security', (tester) => shoot(tester, () => const AccessSecurityPage(), (view, params) => switch (view) {
        'myAccess' => {
            'grants': [
              {'id': 'g1', 'permission': 'refund.issue', 'expiresAt': '2026-11-30T17:10:00Z'},
            ],
            'requests': [
              {'id': 'r1', 'reason': 'Customer CL-4821 was charged twice', 'status': 'APPROVED', 'createdAt': '2026-11-30T15:40:00Z', 'payload': '{"permission":"refund.issue","minutes":30}'},
              {'id': 'r2', 'reason': 'Check a seller’s ID photo for a dispute', 'status': 'PENDING', 'createdAt': '2026-11-30T16:02:00Z', 'payload': '{"permission":"pii.reveal","minutes":15}'},
            ],
            'requestable': ['account.actions', 'kyc.review', 'dispute.decide', 'payout.retry', 'risk.manage', 'data.export', 'pii.reveal'],
            'policy': {'officeOnly': true, 'allowedCidrs': ['102.89.0.0/16'], 'blockLinkedAccounts': true, 'alertOffShift': true, 'requireMoneyReauth': true},
            'currentIp': '203.0.113.7',
          },
        'myApprovals' => const [],
        _ => null,
      }));
}
