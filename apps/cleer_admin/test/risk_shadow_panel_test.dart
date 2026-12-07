import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/widgets/risk_shadow_panel.dart';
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
      'assessment': {'priority': 45, 'band': 'MEDIUM', 'reasons': []},
      'labels': [],
      'reviews': [],
      'caseStatus': 'OPEN',
    };
  }
}

void main() {
  testWidgets('an unresolved case cannot supply a training outcome', (
    tester,
  ) async {
    final api = _Api();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminApiProvider.overrideWithValue(api),
          sessionProvider.overrideWith(
            (ref) async => StaffSession(
              id: 'reviewer',
              name: 'Reviewer',
              email: 'staff@example.com',
              role: 'RISK_ANALYST',
              permissions: {'risk.manage'},
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: RiskOutcomeReview(assessmentId: 'assessment'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.calls.toSet(), {'riskAssessment'});
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'evidence-123');
    await tester.enterText(
      fields.at(1),
      'Documented evidence was reviewed carefully.',
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });
}
