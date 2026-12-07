import 'package:cleer_admin/ui/pages/team_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data. The signed-in person in the harness has id "staff".
void main() {
  testWidgets('team', (tester) => shoot(tester, () => TeamPage(), (view, params) => switch (view) {
        'team' => {
            'staff': [
              {'id': 'staff', 'name': 'Ada Obi', 'email': 'ada.obi@example.com', 'role': 'SUPERVISOR', 'status': 'ACTIVE', 'presence': 'ONLINE', 'skills': ['Disputes', 'Escalations'], 'refundLimit': 1000000, 'shift': '09:00–17:00', 'timeZone': 'Africa/Lagos'},
              {'id': 's2', 'name': 'Tunde Bakare', 'email': 'tunde.bakare@example.com', 'role': 'SUPPORT_AGENT', 'status': 'ACTIVE', 'presence': 'ONLINE', 'skills': ['General', 'Refunds'], 'refundLimit': 500000, 'shift': '08:00–16:00', 'timeZone': 'Africa/Lagos', 'permissionOverrides': {'refund.issue': true, 'data.export': false}},
              {'id': 's3', 'name': 'Ngozi Eze', 'email': 'ngozi.eze@example.com', 'role': 'RISK_ANALYST', 'status': 'ACTIVE', 'presence': 'AWAY', 'skills': ['Fraud', 'KYC/CAC'], 'refundLimit': 0, 'shift': '10:00–18:00', 'timeZone': 'Europe/London'},
              {'id': 's4', 'name': 'Femi Adewale', 'email': 'femi.adewale@example.com', 'role': 'FINANCE_OPS', 'status': 'SUSPENDED', 'presence': 'OFFLINE', 'skills': ['Payouts'], 'refundLimit': 5000000, 'shift': '09:00–17:00', 'timeZone': 'Africa/Lagos'},
              {'id': 's5', 'name': 'Chidi Nwosu', 'email': 'chidi.nwosu@example.com', 'role': 'SUPPORT_AGENT', 'status': 'DEACTIVATED', 'presence': 'OFFLINE', 'skills': [], 'refundLimit': 0, 'shift': '09:00–17:00', 'timeZone': 'Africa/Lagos'},
            ],
            'approvals': [
              {'id': 'a1', 'action': 'staff.role.change', 'requestedByName': 'Kemi Lawal', 'requestedById': 's9', 'reason': 'Tunde is covering the supervisor desk this month', 'createdAt': '2026-11-30T09:12:00Z', 'expiresAt': '2026-12-01T09:12:00Z', 'payload': '{"staffId":"s2","role":"SUPERVISOR"}'},
              {'id': 'a2', 'action': 'staff.permission.override', 'requestedByName': 'Ada Obi', 'requestedById': 'staff', 'reason': 'Ngozi needs to refund fraud victims directly', 'createdAt': '2026-11-30T10:40:00Z', 'expiresAt': '2026-12-01T10:40:00Z', 'payload': '{"staffId":"s3","permission":"refund.issue","value":true}'},
            ],
          },
        'myApprovals' => [
            {'id': 'm1', 'action': 'staff.deactivate', 'reason': 'Chidi left the company on Friday', 'status': 'APPROVED', 'createdAt': '2026-11-29T14:05:00Z'},
            {'id': 'a2', 'action': 'staff.permission.override', 'reason': 'Ngozi needs to refund fraud victims directly', 'status': 'PENDING', 'createdAt': '2026-11-30T10:40:00Z'},
            {'id': 'm3', 'action': 'data.export', 'reason': 'Monthly report for finance', 'status': 'REJECTED', 'createdAt': '2026-11-27T11:20:00Z'},
          ],
        'audit' => [
            {'actorName': 'Tunde Bakare', 'action': 'refund.issue', 'targetType': 'Agreement', 'targetId': 'agr-7f3a91c2-11aa', 'reason': 'Buyer was charged twice for the same order', 'sensitive': true, 'createdAt': '2026-11-30T15:41:00Z'},
            {'actorName': 'Ngozi Eze', 'action': 'pii.reveal', 'targetType': 'User', 'targetId': 'usr-22b8d0e4-90cd', 'reason': 'Checking the phone number for a takeover report', 'sensitive': true, 'createdAt': '2026-11-30T15:02:00Z'},
            {'actorName': 'Ada Obi', 'action': 'approval.request:staff.permission.override', 'targetType': 'ApprovalRequest', 'targetId': 'apr-5510', 'reason': 'Permission change needs a second admin', 'sensitive': true, 'createdAt': '2026-11-30T10:40:00Z'},
            {'actorName': 'Femi Adewale', 'action': 'attempt:payout.changeDestination', 'targetType': 'Payout', 'targetId': 'pay-88c1f02b-7e11', 'reason': 'Seller asked to change bank', 'sensitive': false, 'createdAt': '2026-11-30T08:15:00Z'},
            {'actorName': 'Tunde Bakare', 'action': 'support.reply', 'targetType': 'SupportThread', 'targetId': 'thr-1c9e', 'reason': null, 'sensitive': false, 'createdAt': '2026-11-30T07:58:00Z'},
            {'actorName': 'Ada Obi', 'action': 'copilot.dispute', 'targetType': 'Dispute', 'targetId': 'dsp-41aa', 'sensitive': false, 'createdAt': '2026-11-29T16:30:00Z'},
          ],
        'insiderRisk' => [
            {'staffId': 's4', 'name': 'Femi Adewale', 'role': 'FINANCE_OPS', 'sensitive': 14, 'reveals': 6, 'offShift': 3, 'score': 84},
            {'staffId': 's3', 'name': 'Ngozi Eze', 'role': 'RISK_ANALYST', 'sensitive': 9, 'reveals': 4, 'offShift': 1, 'score': 49},
            {'staffId': 's2', 'name': 'Tunde Bakare', 'role': 'SUPPORT_AGENT', 'sensitive': 4, 'reveals': 1, 'offShift': 0, 'score': 16},
            {'staffId': 'staff', 'name': 'Ada Obi', 'role': 'SUPERVISOR', 'sensitive': 2, 'reveals': 0, 'offShift': 0, 'score': 6},
          ],
        _ => null,
      }));
}
