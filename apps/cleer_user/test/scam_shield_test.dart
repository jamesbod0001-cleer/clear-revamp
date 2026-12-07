import 'package:cleer/ui/security/verify_link/verify_link_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _LinkRepository extends Fake implements GrowthRepository {
  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(
    String kind,
    Map<String, dynamic> params,
  ) async => const Failure(DataFailure.unknown(message: 'Offline'));
}

void main() {
  testWidgets('an unavailable link check is not shown as a missing link', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const VerifyLinkScreen(),
      overrides: [
        growthRepositoryProvider.overrideWithValue(_LinkRepository()),
      ],
    );
    await tester.enterText(
      find.byType(TextField),
      'https://cleerpayments.com/s/ada',
    );
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(find.text('Check unavailable'), findsOneWidget);
    expect(find.textContaining('Try again before paying'), findsOneWidget);
  });
}
