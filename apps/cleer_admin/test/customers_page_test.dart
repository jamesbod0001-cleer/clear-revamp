import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/customers_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class CustomerApi extends AdminApi {
  CustomerApi({this.healthy = false});
  final bool healthy;
  final calls = <Map<String, dynamic>>[];
  final actions = <Map<String, dynamic>>[];
  @override
  Future<ActionResult> action(String action, Map<String, dynamic> payload, {String? reason}) async {
    actions.add({'action': action, 'reason': reason, ...payload});
    return const ActionResult(ok: true, message: 'Done');
  }
  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(
    String view, [
    Map<String, dynamic> params = const {},
  ]) async {
    calls.add({'view': view, ...params});
    final customer = {
      'id': 'u',
      'displayName': 'J. D.',
      'email': '[email hidden]',
      'phoneNumber': '••••1234',
      'stage': 'PROFILE_CREATED',
      'profileExists': true,
      'createdAt': '2026-11-13T12:00:00Z',
      'verification': {'email': true, 'sms': false},
      'kycTier': 'PHONE',
      'accountStatus': 'ACTIVE',
    };
    if (view == 'customerSupport' && healthy)
      return {
        'userId': 'u', 'snapshotAt': '2026-11-30T12:00:00Z',
        'access': {'status': 'CONFIRMED', 'enabled': true, 'accountStatus': 'ACTIVE', 'phoneVerified': true, 'emailVerified': true, 'mfa': [], 'canSendReset': true, 'problems': []},
        'identity': {'tier': 'NIN', 'verified': true, 'locked': false, 'attemptsLeft': 3, 'decision': 'ALLOW', 'summary': 'Verified (NIN).', 'lockedAt': null, 'unlockedAt': null, 'inReviewId': null, 'holdsIdClaim': true, 'attempts': []},
        'deliveries': [],
      };
    if (view == 'customerSupport')
      return {
        'userId': 'u',
        'snapshotAt': '2026-11-30T12:00:00Z',
        'access': {
          'status': 'CONFIRMED', 'enabled': true, 'accountStatus': 'ACTIVE', 'phoneVerified': false, 'emailVerified': true,
          'mfa': ['AUTHENTICATOR'], 'canSendReset': true,
          'problems': [
            {'code': 'MFA_ON', 'text': 'Two-step sign-in is on (authenticator app).', 'fix': 'access.clearMfa'},
          ],
        },
        'identity': {
          'tier': 'PHONE', 'verified': false, 'locked': true, 'attemptsLeft': 0, 'decision': 'LOCKED',
          'summary': 'Locked after 5 failed attempts in 7 days.', 'lockedAt': '2026-11-29T22:12:54Z', 'unlockedAt': null,
          'inReviewId': null, 'holdsIdClaim': false,
          'attempts': [
            {'id': 'a1', 'idType': 'NIN', 'status': 'FAILED', 'reason': 'REJECTED_BY_REVIEW', 'reasonText': 'A reviewer rejected the check.', 'createdAt': '2026-11-29T21:57:15Z'},
          ],
        },
        'deliveries': [
          {'id': 's1', 'agreementId': 'g1', 'shortCode': 'CL-1', 'role': 'BUYER', 'status': 'ISSUE', 'statusText': 'Problem reported',
           'method': 'RIDER', 'provider': null, 'riderName': 'Musa', 'waybillNumber': null,
           'lastEvent': {'type': 'ISSUE', 'note': 'Seller not reachable', 'at': '2026-11-30T10:00:00Z'},
           'issue': {'type': 'ISSUE', 'note': 'Seller not reachable', 'at': '2026-11-30T10:00:00Z'},
           'needsAttention': true, 'stale': false, 'createdAt': '2026-11-30T09:00:00Z'},
        ],
      };
    if (view == 'customers')
      return {
        'customers': params['q'] == 'missing' ? [] : [customer],
        'total': params['q'] == 'missing' ? 0 : 1,
        'nextCursor': null,
        'summary': {
          'total': 1,
          'profiles': 1,
          'contactPending': 0,
          'profilePending': 0,
        },
      };
    return {
      'customer': customer,
      for (final k in [
        'agreements',
        'verification',
        'payments',
        'deliveries',
        'disputes',
        'payouts',
        'refunds',
        'referrals',
        'support',
        'timeline',
      ])
        k: [],
    };
  }
}

void main() {
  Future<void> pump(WidgetTester tester, Widget page, CustomerApi api, {Set<String> permissions = const {'customers.read', 'support.reply'}, String role = 'SUPPORT_AGENT'}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminApiProvider.overrideWithValue(api),
          sessionProvider.overrideWith(
            (ref) async => StaffSession(
              id: 'staff',
              name: 'Staff',
              email: 'staff@example.com',
              role: role,
              permissions: permissions,
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: page),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('mobile directory shows registration data and server search', (
    tester,
  ) async {
    final api = CustomerApi();
    await pump(tester, const CustomersPage(), api);
    await tester.scrollUntilVisible(find.text('J. D.'), 150, scrollable: find.byType(Scrollable).last);
    expect(find.text('J. D.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(api.calls.last['q'], 'missing');
    await tester.scrollUntilVisible(find.text('No customers match these filters.'), 100, scrollable: find.byType(Scrollable).last);
    expect(find.text('No customers match these filters.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'journey separates contact proof and restricts sensitive controls',
    (tester) async {
      await pump(tester, const CustomerJourneyPage(id: 'u'), CustomerApi());
      // Contact proof is shown per channel: a verified email never implies a verified phone.
      await tester.scrollUntilVisible(find.textContaining('[email hidden] — verified'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('[email hidden] — verified'), findsOneWidget);
      expect(find.textContaining('••••1234 — not verified'), findsOneWidget);
      expect(find.textContaining('does not verify the phone'), findsOneWidget);
      expect(find.text('Reveal contact details'), findsNothing);
      expect(find.text('Account & risk controls'), findsNothing);
      expect(find.text('Create support case'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('support agent sees what needs attention and only the low-risk fixes', (tester) async {
    await pump(tester, const CustomerJourneyPage(id: 'u'), CustomerApi(),
        permissions: {'customers.read', 'support.reply', 'account.access', 'delivery.manage'});
    tester.view.physicalSize = const Size(1280, 4000);
    await tester.pumpAndSettle();
    // At a glance, then one line per blocker with its fix (or who to ask).
    expect(find.text('Needs attention (2)'), findsOneWidget);
    expect(find.text('ID verification is locked'), findsOneWidget);
    expect(find.text('Ask an ID reviewer or supervisor to unlock it.'), findsOneWidget);
    expect(find.text('Unlock'), findsNothing);
    expect(find.text('Delivery CL-1: problem reported'), findsOneWidget);
    expect(find.text('Seller not reachable'), findsOneWidget);
    expect(find.text('Open delivery'), findsOneWidget);
    // Sign-in tab: low-risk fixes only.
    expect(find.text('Send password reset code'), findsOneWidget);
    expect(find.text('Sign out everywhere'), findsOneWidget);
    expect(find.text('Clear two-step sign-in'), findsNothing);
    // One topic at a time: ID attempts appear only on their tab, in plain words.
    expect(find.text('A reviewer rejected the check.'), findsNothing);
    await tester.tap(find.text('ID verification').last);
    await tester.pumpAndSettle();
    expect(find.text('A reviewer rejected the check.'), findsOneWidget);
    expect(find.text('Unlock verification'), findsNothing);
    expect(find.text('Send password reset code'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('ID reviewer with account permissions can unlock and clear two-step sign-in', (tester) async {
    await pump(tester, const CustomerJourneyPage(id: 'u'), CustomerApi(), role: 'SUPERVISOR',
        permissions: {'customers.read', 'account.access', 'account.actions', 'kyc.review'});
    tester.view.physicalSize = const Size(1280, 4000);
    await tester.pumpAndSettle();
    expect(find.text('Unlock'), findsOneWidget);
    expect(find.text('Clear two-step sign-in'), findsOneWidget);
    await tester.tap(find.text('ID verification').last);
    await tester.pumpAndSettle();
    expect(find.text('Unlock verification'), findsOneWidget);
    expect(find.text('Remove verification'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('support can change a customer name: asks for the name, then a reason, then sends both', (tester) async {
    final api = CustomerApi();
    await pump(tester, const CustomerJourneyPage(id: 'u'), api, permissions: {'customers.read', 'support.reply', 'account.access'});
    tester.view.physicalSize = const Size(1280, 4000);
    await tester.pumpAndSettle();
    expect(find.text('Corrects a misspelt or wrong name. Confirm who they are first.'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Change'));
    await tester.pumpAndSettle();
    expect(find.text('Name now: J. D.'), findsOneWidget);
    // A name with a digit is stopped before anything is sent.
    await tester.enterText(find.byKey(const Key('changeNameFirst')), 'Adeola1');
    await tester.enterText(find.byKey(const Key('changeNameLast')), 'Adegbaju');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Letters only, 2 to 40 characters'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('changeNameFirst')), 'Adeola');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Change the name to Adeola Adegbaju?'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Customer asked on a call');
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(api.actions, [
      {'action': 'user.changeName', 'reason': 'Customer asked on a call', 'userId': 'u', 'firstName': 'Adeola', 'lastName': 'Adegbaju'},
    ]);
    expect(tester.takeException(), isNull);
  });
  testWidgets('a name from an ID check says a second admin must approve', (tester) async {
    await pump(tester, const CustomerJourneyPage(id: 'u'), CustomerApi(healthy: true), permissions: {'customers.read', 'account.access'});
    tester.view.physicalSize = const Size(1280, 4000);
    await tester.pumpAndSettle();
    expect(find.text('For a name that is wrong on the account. It came from their ID check, so a second admin must approve.'), findsOneWidget);
  });
  testWidgets('staff who cannot fix sign-in see no Change name button', (tester) async {
    await pump(tester, const CustomerJourneyPage(id: 'u'), CustomerApi(healthy: true), permissions: {'customers.read'});
    tester.view.physicalSize = const Size(1280, 4000);
    await tester.pumpAndSettle();
    expect(find.text('Change name'), findsNothing);
  });
  testWidgets('a customer with no problems says so', (tester) async {
    await pump(tester, const CustomerJourneyPage(id: 'u'), CustomerApi(healthy: true));
    tester.view.physicalSize = const Size(1280, 4000);
    await tester.pumpAndSettle();
    expect(find.text('Nothing needs attention'), findsOneWidget);
    expect(find.text('Can sign in'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
