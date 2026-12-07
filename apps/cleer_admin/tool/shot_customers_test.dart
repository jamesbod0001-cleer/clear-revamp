import 'package:cleer_admin/ui/pages/customers_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'shot_harness.dart';

// Invented sample data.
void main() {
  testWidgets('customers list', (tester) => shoot(tester, () => const CustomersPage(), (view, params) => switch (view) {
        'customers' => {
            'customers': [
              {'id': 'u-1001', 'displayName': 'Chidi O.', 'email': 'c•••@example.com', 'phoneNumber': '••••5567', 'stage': 'PROFILE_CREATED', 'kycTier': 'NIN', 'accountStatus': 'ACTIVE', 'createdAt': '2026-10-02T10:00:00Z'},
              {'id': 'u-1002', 'displayName': 'Halima S.', 'email': 'h•••@example.com', 'phoneNumber': '••••0912', 'stage': 'PROFILE_CREATED', 'kycTier': 'BUSINESS', 'accountStatus': 'ACTIVE', 'createdAt': '2026-10-19T14:22:00Z'},
              {'id': 'u-1003', 'displayName': 'Tobi A.', 'email': null, 'phoneNumber': '••••3378', 'stage': 'PROFILE_PENDING', 'kycTier': 'PHONE', 'accountStatus': 'ACTIVE', 'createdAt': '2026-11-27T08:45:00Z'},
              {'id': 'u-1004', 'displayName': 'New sign-up', 'email': 'n•••@example.com', 'phoneNumber': null, 'stage': 'CONTACT_PENDING', 'kycTier': null, 'accountStatus': null, 'createdAt': '2026-11-30T07:10:00Z'},
              {'id': 'u-1005', 'displayName': 'Ifeanyi N.', 'email': 'i•••@example.com', 'phoneNumber': '••••7741', 'stage': 'ACCOUNT_RESTRICTED', 'kycTier': 'NIN', 'accountStatus': 'SUSPENDED', 'createdAt': '2026-09-11T16:30:00Z'},
              {'id': 'u-1006', 'displayName': 'Ngozi E.', 'email': 'n•••@example.com', 'phoneNumber': '••••2204', 'stage': 'PASSWORD_ACTION_REQUIRED', 'kycTier': 'PHONE', 'accountStatus': 'FROZEN', 'createdAt': '2026-08-30T12:05:00Z'},
            ],
            'total': 1284, 'nextCursor': 'next',
            'summary': {'total': 1284, 'profiles': 1105, 'contactPending': 96, 'profilePending': 83},
          },
        _ => null,
      }));
}
