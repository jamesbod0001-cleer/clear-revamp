import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/pages/access_security_page.dart';
import 'package:cleer_admin/ui/pages/verification_page.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class FakeAdminApi extends AdminApi {
  @override Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  final calls = <Map<String, dynamic>>[];
  @override Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async {
    calls.add({'view': view, ...params});
    if (view == 'myApprovals') return [];
    if (view == 'myAccess') return {'requestable': ['refund.issue'], 'grants': [], 'requests': [], 'policy': {}, 'currentIp': null};
    if (view == 'kycQueue') return {'identity': [{'id': 'v', 'ninLast4': '1234', 'adultVerified': true, 'legalFirstName': 'Jane', 'legalLastName': 'Doe'}], 'business': []};
    throw StateError(view);
  }
}
void main() {
  Future<void> pump(WidgetTester tester, Widget page, FakeAdminApi api) async {
    tester.view.physicalSize = const Size(1440, 1000); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(overrides: [adminApiProvider.overrideWithValue(api), sessionProvider.overrideWith((ref) async => const StaffSession(id: 'staff', name: 'Staff', email: 'staff@example.com', role: 'SUPPORT_AGENT', permissions: {'access.request'}))], child: MaterialApp(localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales, home: Scaffold(body: page))));
    await tester.pumpAndSettle();
  }
  testWidgets('ordinary employee sees access requests without super-admin policy controls', (tester) async {
    await pump(tester, const AccessSecurityPage(), FakeAdminApi());
    expect(find.text('Temporary access'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(find.text('Security rules for all staff'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('manual identity approval stays disabled until an audited reveal', (tester) async {
    final api = FakeAdminApi();
    await pump(tester, const VerificationPage(), api);
    final approve = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Approve'));
    expect(approve.onPressed, isNull);
    expect(find.byType(TextField), findsNothing);
    expect(api.calls.single['reveal'], false);
  });
}
