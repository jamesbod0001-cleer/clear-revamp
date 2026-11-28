import 'package:cleer/ui/ava/widgets/ava_draft_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  testWidgets(
    'Ava cannot change agreement text until explicitly reviewed and applied',
    (tester) async {
      String? applied;
      await pumpScreen(
        tester,
        Scaffold(
          body: AvaDraftButton(
            agent: 'AGREEMENT',
            onUse: (text) => applied = text,
          ),
        ),
        size: const Size(500, 1100),
        overrides: [
          avaDraftServiceProvider.overrideWithValue(
            (agent, prompt) async => {
              'mode': 'AI',
              'summary': 'Proposed terms',
              'draft': 'Supply the agreed item. Confirm delivery date.',
              'checks': ['Confirm the date.'],
              'requiresReview': true,
            },
          ),
        ],
      );
      await tester.tap(find.text('Draft with Ava'));
      await settle(tester);
      await tester.enterText(
        find.byType(TextField),
        'Draft terms for a delivery',
      );
      await settle(tester);
      await tester.tap(find.text('Suggest clearer versions'));
      await settle(tester);
      expect(applied, isNull);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use this description'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byType(CheckboxListTile));
      await settle(tester);
      await tester.ensureVisible(find.text('Use this description'));
      await tester.tap(find.text('Use this description'));
      await settle(tester);
      expect(applied, 'Supply the agreed item. Confirm delivery date.');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('unavailable model does not offer an invented draft to apply', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const Scaffold(body: AvaDraftSheet(agent: 'SELLER')),
      size: const Size(500, 1000),
      overrides: [
        avaDraftServiceProvider.overrideWithValue(
          (agent, prompt) async => {
            'mode': 'UNAVAILABLE',
            'summary': 'Please continue manually.',
            'draft': '',
            'checks': [],
            'requiresReview': true,
          },
        ),
      ],
    );
    await tester.enterText(find.byType(TextField), 'A used laptop');
    await settle(tester);
    await tester.tap(find.text('Generate draft'));
    await settle(tester);
    expect(find.text('Ava is temporarily unavailable'), findsOneWidget);
    expect(find.text('Use this draft'), findsNothing);
    expect(find.text('Copy draft'), findsNothing);
  });
  testWidgets('the customer chooses between Ava\'s versions of their own description', (tester) async {
    String? applied, sentPrompt;
    await pumpScreen(
      tester,
      Scaffold(
        body: AvaDraftButton(
          agent: 'AGREEMENT',
          promptBuilder: () => 'iphone 12 blue',
          factsBuilder: () => 'Amount: NGN 15000.',
          onUse: (text) => applied = text,
        ),
      ),
      size: const Size(500, 1400),
      overrides: [
        avaDraftServiceProvider.overrideWithValue((agent, prompt) async {
          sentPrompt = prompt;
          return {
            'mode': 'AI',
            'summary': 'Clearer versions of your description',
            'draft': 'Used iPhone 12, blue.',
            'options': [
              {'label': 'Clear and short', 'text': 'Used iPhone 12, blue.'},
              {'label': 'Detailed', 'text': 'One used Apple iPhone 12 in blue. [to confirm: storage]'},
              {'label': 'Checklist', 'text': '- Item: iPhone 12\n- Colour: blue'},
            ],
            'checks': ['Which storage size?'],
            'requiresReview': true,
          };
        }),
      ],
    );
    await tester.tap(find.text('Draft with Ava'));
    await settle(tester);
    await tester.tap(find.text('Suggest clearer versions'));
    await settle(tester);
    expect(sentPrompt, contains('iphone 12 blue'));
    expect(sentPrompt, contains('NGN 15000'));
    expect(find.text('Choose the version you like'), findsOneWidget);
    expect(find.text('Checklist'), findsOneWidget);
    await tester.tap(find.text('Detailed'));
    await settle(tester);
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await settle(tester);
    await tester.ensureVisible(find.text('Use this description'));
    await tester.tap(find.text('Use this description'));
    await settle(tester);
    expect(applied, 'One used Apple iPhone 12 in blue. [to confirm: storage]');
    expect(tester.takeException(), isNull);
  });
}
