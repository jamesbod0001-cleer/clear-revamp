import 'package:cleer/ui/profile/close_account/exit_survey_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'screenshots/harness.dart';

void main() {
  testWidgets('Close account → bad dispute experience → Request a review files the review, then opens the chat', (tester) async {
    var filed = 0, loggedOnly = 0;
    await pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => ExitSurveySheet.show(
                context,
                ExitSurveySheet(
                  onPause: () async {},
                  onCloseAnyway: (_, _, _) async => null,
                  onContactSupport: (_) => loggedOnly++,
                  onRequestReview: () async {
                    filed++;
                    return true;
                  },
                ),
              ),
              child: const Text('close account'),
            ),
          ),
        ),
      ),
      extraRoutes: [
        GoRoute(
          path: '/profile/help_support',
          builder: (_, __) => const Scaffold(body: Text('support chat')),
        ),
      ],
    );
    await tester.tap(find.text('close account'));
    await settle(tester);
    await tester.tap(find.text('I had a bad dispute experience'));
    await settle(tester);
    await tester.tap(find.text('Request a review'));
    await settle(tester);
    expect(filed, 1, reason: 'a real review request is sent');
    expect(loggedOnly, 0, reason: 'not just a survey row');
    expect(find.text('support chat'), findsOneWidget);
  });

  testWidgets('Close account → fees too high offers pausing, never a fee-free deal', (tester) async {
    var paused = 0;
    await pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => ExitSurveySheet.show(context, ExitSurveySheet(onPause: () async => paused++, onCloseAnyway: (_, _, _) async => null)),
              child: const Text('close account'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('close account'));
    await settle(tester);
    for (final reason in ['Fees are too high', 'Payouts or releases are slow']) {
      await tester.tap(find.text(reason));
      await settle(tester);
      expect(find.textContaining('fee-free'), findsNothing, reason: reason);
      expect(find.text('Pause my account'), findsOneWidget, reason: reason);
    }
    await tester.tap(find.text('Pause my account'));
    await settle(tester);
    expect(paused, 1);
  });
}
