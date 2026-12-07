import 'package:cleer_admin/ui/pages/verification_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data.
void main() {
  testWidgets('verification', (tester) => shoot(tester, () => const VerificationPage(), (view, params) => switch (view) {
        'kycQueue' => {
            'identity': [
              {'id': 'v1', 'userId': 'usr-1', 'ninLast4': '4821', 'status': 'MANUAL_REVIEW', 'failureReason': 'FACE_MATCH_REVIEW', 'nameMatchScore': 0.91, 'livenessScore': 0.72, 'provider': 'Prembly', 'createdAt': '2026-11-30T11:20:00Z', 'adultVerified': true, 'selfieKey': 'kyc/usr-1/selfie.jpg'},
              {'id': 'v2', 'userId': 'usr-2', 'ninLast4': '0193', 'status': 'MANUAL_REVIEW', 'failureReason': 'NAME_MISMATCH', 'nameMatchScore': 0.54, 'livenessScore': 0.96, 'provider': 'Prembly', 'createdAt': '2026-11-30T09:05:00Z', 'adultVerified': false},
            ],
            'business': [
              {'id': 'b1', 'registeredName': 'Bola Fabrics Limited', 'type': 'RC', 'number': '1482230', 'status': 'UNDER_REVIEW', 'role': 'director', 'registryStatus': 'ACTIVE', 'documentKeys': ['kyb/usr-3/certificate.pdf', 'kyb/usr-3/status-report.pdf'], 'createdAt': '2026-11-29T13:45:00Z'},
              {'id': 'b2', 'registeredName': 'Sunrise Phone Accessories', 'type': 'BN', 'number': '3390127', 'status': 'SUBMITTED', 'role': 'proprietor', 'registryStatus': 'inactive', 'documentKeys': ['kyb/usr-4/certificate.jpg'], 'createdAt': '2026-11-30T08:10:00Z'},
            ],
            'locked': [
              {'userId': 'usr-5', 'lockedAt': '2026-11-28T18:30:00Z', 'user': {'name': 'Halima S.'}},
              {'userId': 'usr-6', 'lockedAt': '2026-11-30T07:12:00Z', 'user': {'name': 'Emeka O.'}},
            ],
          },
        _ => null,
      }));
}
