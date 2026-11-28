import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/customers_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class CustomerApi extends AdminApi {
  final calls = <Map<String, dynamic>>[];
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
  Future<void> pump(WidgetTester tester, Widget page, CustomerApi api) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminApiProvider.overrideWithValue(api),
          sessionProvider.overrideWith(
            (ref) async => const StaffSession(
              id: 'staff',
              name: 'Staff',
              email: 'staff@example.com',
              role: 'SUPPORT_AGENT',
              permissions: {'customers.read', 'support.reply'},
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
      expect(
        find.textContaining('Email: Verified · Phone: Not verified'),
        findsOneWidget,
      );
      expect(find.text('Reveal contact details'), findsNothing);
      expect(find.text('Account & risk controls'), findsNothing);
      expect(find.text('Create support case'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
