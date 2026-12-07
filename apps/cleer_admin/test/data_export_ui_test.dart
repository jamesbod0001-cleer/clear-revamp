import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/data/staff_rules.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/exceptions_page.dart';
import 'package:cleer_admin/ui/widgets/my_requests.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const financeOps = {'customers.read', 'refund.issue', 'payout.retry', 'data.export'};

class FakeAdminApi extends AdminApi {
  final actions = <(String, Map<String, dynamic>)>[];
  @override Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async {
    if (view == 'exceptions') {
      return params['status'] != 'OPEN' ? [] : [
        {'id': 'case', 'kind': 'DATA_EXPORT', 'severity': 'LOW', 'status': 'OPEN', 'userId': 'cust', 'summary': 'NDPA data export requested', 'createdAt': '2026-12-01T08:00:00Z'},
      ];
    }
    if (view == 'myApprovals') {
      return [{'id': 'ap', 'action': 'dataExport.fulfil', 'status': 'APPROVED', 'reason': 'Customer asked', 'createdAt': '2026-12-01T09:00:00Z', 'expiresAt': '2999-01-01T00:00:00Z'}];
    }
    throw StateError(view);
  }
  @override Future<ActionResult> action(String action, Map<String, dynamic> payload, {String? reason}) async {
    actions.add((action, payload));
    if (action == 'approval.execute') return const ActionResult(ok: true, message: 'Export ready.', data: {'email': 'ada@example.com', 'url': 'https://files.example/export.json?sig=1'});
    return const ActionResult(ok: true, message: 'Done');
  }
}

void main() {
  Future<void> pump(WidgetTester tester, Widget page, FakeAdminApi api, Set<String> permissions) async {
    tester.view.physicalSize = const Size(1440, 1400); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(overrides: [adminApiProvider.overrideWithValue(api), sessionProvider.overrideWith((ref) async => StaffSession(id: 'staff', name: 'Staff', email: 'staff@example.com', role: 'FINANCE_OPS', permissions: permissions))], child: MaterialApp(localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales, home: Scaffold(body: page))));
    await tester.pumpAndSettle();
  }

  test('export staff may resolve a data request case and nothing else; risk staff resolve any case', () {
    expect(canResolveCase({'kind': 'DATA_EXPORT', 'status': 'OPEN'}, financeOps), isTrue);
    expect(canResolveCase({'kind': 'PAYOUT_FAILED', 'status': 'OPEN'}, financeOps), isFalse);
    expect(canResolveCase({'kind': 'DATA_EXPORT', 'status': 'RESOLVED'}, financeOps), isFalse);
    expect(canResolveCase({'kind': 'PAYOUT_FAILED', 'status': 'IN_PROGRESS'}, {'risk.manage'}), isTrue);
    expect(canResolveCase({'kind': 'DATA_EXPORT', 'status': 'OPEN'}, {'customers.read'}), isFalse);
    expect(resolveCaseAction(financeOps), 'dataExport.close');
    expect(resolveCaseAction({'risk.manage', 'data.export'}), 'exception.update');
  });

  testWidgets('finance ops can prepare the export from the case and then mark the case resolved', (tester) async {
    final api = FakeAdminApi();
    await pump(tester, ExceptionsPage(), api, financeOps);
    await tester.tap(find.textContaining('NDPA data export requested').first);
    await tester.pumpAndSettle();
    expect(find.text('Prepare the export'), findsOneWidget);
    expect(find.text('Mark as resolved'), findsOneWidget);
    // Finance Ops cannot take a case; that stays with risk staff.
    expect(find.text('Take this case'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Prepare'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Customer asked for their data');
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(api.actions.single.$1, 'dataExport.fulfil');
    expect(api.actions.single.$2, {'userId': 'cust'});

    await tester.tap(find.widgetWithText(FilledButton, 'Resolve'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Link emailed to the customer today');
    await tester.tap(find.widgetWithText(FilledButton, 'Resolve').last);
    await tester.pumpAndSettle();
    expect(api.actions.last.$1, 'dataExport.close');
    expect(api.actions.last.$2['id'], 'case');
    expect(api.actions.last.$2['resolution'], 'Link emailed to the customer today');
    expect(tester.takeException(), isNull);
  });

  testWidgets('carrying out an approved export shows the link, who to send it to, and does not promise 7 days', (tester) async {
    final api = FakeAdminApi();
    await pump(tester, const SingleChildScrollView(child: MyRequests()), api, financeOps);
    await tester.tap(find.widgetWithText(FilledButton, 'Carry out'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Approved by a second admin');
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(api.actions.single.$1, 'approval.execute');
    expect(api.actions.single.$2, {'id': 'ap'});
    expect(find.text('The file is ready'), findsOneWidget);
    expect(find.text('https://files.example/export.json?sig=1'), findsOneWidget);
    expect(find.textContaining('ada@example.com'), findsOneWidget);
    expect(find.textContaining('can stop working within hours'), findsOneWidget);
    expect(find.textContaining('7 days'), findsNothing);
    expect(find.textContaining('Prepare the export'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Copy link'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
