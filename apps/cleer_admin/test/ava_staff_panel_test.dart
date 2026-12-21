import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/widgets/ava_staff_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Api extends AdminApi {
  final calls = <String>[];
  @override
  Future<dynamic> query(
    String view, [
    Map<String, dynamic> params = const {},
  ]) async {
    calls.add(view);
    return {
      'mode': 'AI',
      'summary': 'Check the pending payout.',
      'checks': ['Verify provider status.'],
      'sourceIds': [],
      'sampledAt': '2026-11-12T12:00:00Z',
      'recordCount': 1,
      'truncated': true,
    };
  }
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    _Api api,
    Set<String> permissions,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminApiProvider.overrideWithValue(api),
          sessionProvider.overrideWith(
            (ref) async => StaffSession(
              id: 'staff',
              name: 'Staff',
              email: 'staff@example.com',
              role: 'FINANCE_OPS',
              permissions: permissions,
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SingleChildScrollView(child: AvaStaffPanel(risk: false)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'staff inference runs only on request and identifies partial snapshots',
    (tester) async {
      final api = _Api();
      await pump(tester, api, {'payout.retry'});
      expect(api.calls, isEmpty);
      await tester.tap(find.text('Review current snapshot'));
      await tester.pumpAndSettle();
      expect(api.calls, ['avaOperations']);
      expect(find.text('Check the pending payout.'), findsOneWidget);
      expect(find.textContaining('Partial snapshot'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'staff with none of the copilot permissions do not see operations inference controls',
    (tester) async {
      final api = _Api();
      // Support, dispute and risk staff now use the Ops Copilot too (it reads only what their role may see).
      await pump(tester, api, {'customers.read'});
      expect(find.text('Review current snapshot'), findsNothing);
      expect(api.calls, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
