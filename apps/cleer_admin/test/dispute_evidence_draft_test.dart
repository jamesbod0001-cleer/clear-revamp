import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/widgets/dispute_copilot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _DisputeApi extends AdminApi {
  final actions = <String>[];

  @override
  Future<dynamic> query(
    String view, [
    Map<String, dynamic> params = const {},
  ]) async => {
    'mode': 'AI',
    'summary': 'Check delivery proof.',
    'suggestedDecision': 'NEEDS_REVIEW',
    'missingEvidence': ['Please upload the delivery photo.'],
  };

  @override
  Future<ActionResult> action(
    String action,
    Map<String, dynamic> payload, {
    String? reason,
  }) async {
    actions.add(action);
    return ActionResult(ok: true, message: 'Sent');
  }
}

void main() {
  testWidgets('Copilot opens a draft for review without sending it', (
    tester,
  ) async {
    final api = _DisputeApi();
    String? draft;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [adminApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: DisputeCopilot(
                disputeId: 'dispute',
                onDraftRequest: (value) => draft = value,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Review evidence'));
    await tester.pumpAndSettle();

    final button = find.text('Draft evidence request');
    await tester.ensureVisible(button);
    await tester.tap(button);
    expect(draft, 'Please upload the delivery photo.');
    expect(api.actions, isEmpty);
  });
}
