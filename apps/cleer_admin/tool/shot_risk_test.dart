import 'package:cleer_admin/ui/pages/risk_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data.
void main() {
  testWidgets('risk and links', (tester) => shoot(tester, () => const RiskPage(), (view, params) => switch (view) {
        'exceptions' => [
            {'id': 'e1', 'kind': 'ACCOUNT_TAKEOVER', 'severity': 'HIGH', 'status': 'OPEN', 'summary': 'Password and payout bank account were both changed within 10 minutes from a new phone.', 'userId': 'u-1001', 'agreementId': null, 'createdAt': '2026-11-30T08:12:00Z'},
            {'id': 'e2', 'kind': 'SUSPICIOUS_LINK', 'severity': 'MEDIUM', 'status': 'OPEN', 'summary': 'A seller sent a buyer a link to a website that copies the Cleer sign-in page.', 'userId': 'u-1002', 'agreementId': 'a-2201', 'createdAt': '2026-11-30T09:40:00Z'},
            {'id': 'e3', 'kind': 'DUPLICATE_ACCOUNT', 'severity': 'MEDIUM', 'status': 'OPEN', 'summary': 'Two accounts are using the same ID number.', 'userId': 'u-1003', 'agreementId': null, 'createdAt': '2026-11-29T17:05:00Z'},
            {'id': 'e4', 'kind': 'LIMIT_BREACH', 'severity': 'LOW', 'status': 'OPEN', 'summary': 'Three deals in one day add up to more than the account limit.', 'userId': 'u-1004', 'agreementId': 'a-2207', 'createdAt': '2026-11-29T11:30:00Z'},
            {'id': 'e5', 'kind': 'PAYOUT_FAILED', 'severity': 'HIGH', 'status': 'OPEN', 'summary': 'Not a fraud warning, so it is not shown here.', 'userId': 'u-1005', 'createdAt': '2026-11-29T11:30:00Z'},
          ],
        'riskAssessments' => {
            'assessments': [
              {'id': 'r1', 'band': 'HIGH', 'priority': 70, 'engineVersion': 'rules-1', 'createdAt': '2026-11-30T08:20:00Z'},
              {'id': 'r2', 'band': 'MEDIUM', 'priority': 35, 'engineVersion': 'rules-1', 'createdAt': '2026-11-30T09:55:00Z'},
            ],
            'partial': false,
          },
        'riskAssessment' => {
            'assessment': {'id': 'r1', 'band': 'HIGH', 'priority': 70, 'engineVersion': 'rules-1', 'createdAt': '2026-11-30T08:20:00Z',
              'reasons': [
                {'code': 'KIND_BASE', 'points': 55, 'explanation': 'Account takeover warnings start with a high score.'},
                {'code': 'HIGH_SEVERITY', 'points': 15, 'explanation': 'High-severity cases are reviewed earlier.'},
              ]},
            'caseStatus': 'RESOLVED',
            'sourceCase': {'id': 'e1', 'kind': 'ACCOUNT_TAKEOVER', 'status': 'RESOLVED', 'summary': 'Password and payout bank account were both changed within 10 minutes from a new phone.', 'resolution': 'Customer confirmed by phone that it was not them. Account frozen and bank change reversed.', 'agreementId': null},
            'labelCurrent': true,
            'labels': [
              {'id': 'l1', 'outcome': 'CONFIRMED_FRAUD', 'notes': 'Customer confirmed on a recorded call that they did not change the bank account.', 'evidenceRefs': ['CASE-1042', 'CALL-8831'], 'reviewedById': 'someone-else', 'createdAt': '2026-11-30T10:00:00Z'},
            ],
            'reviews': [],
          },
        _ => null,
      }));
}
