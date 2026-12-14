import 'package:cleer/ui/ava/widgets/ava_listing_coach_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  test('a turn is read from the server’s answer; no question means Ava is done', () {
    final t = coachTurnOf({'draft': ' Soft wig. ', 'question': {'text': 'What colour?', 'chips': ['Black', '', 5, 'Brown']}, 'done': false});
    expect([t.draft, t.question, t.done], ['Soft wig.', 'What colour?', false]);
    expect(t.chips, ['Black', 'Brown']);
    final none = coachTurnOf({'draft': '', 'question': null}, fallback: 'my words');
    expect([none.draft, none.question, none.done], ['my words', null, true]);
    expect(none.chips, isEmpty);
    expect(coachTurnOf('nonsense').done, isTrue);
  });

  /// Opens the sheet over a page, as the listing form does. [turns] are Ava's answers in order.
  Future<({List<Map<String, dynamic>> sent, List<String?> used})> open(WidgetTester tester, List<CoachTurn> turns, {bool fails = false}) async {
    final sent = <Map<String, dynamic>>[];
    final used = <String?>[];
    await pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => used.add(await showAvaListingCoach(context, title: 'Bone straight wig', description: 'soft', category: 'physical_goods')),
            child: const Text('open'),
          ),
        ),
      ),
      size: const Size(420, 1000),
      overrides: [
        listingCoachServiceProvider.overrideWithValue((payload) async {
          sent.add(payload);
          if (fails) throw Exception('down');
          return turns[(sent.length - 1).clamp(0, turns.length - 1)];
        }),
      ],
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    return (sent: sent, used: used);
  }

  const first = (draft: 'A soft bone straight wig.', question: 'What colour is it?', chips: ['Black', 'Brown'], done: false);
  const second = (draft: 'A soft black bone straight wig.', question: 'Is it new or used?', chips: ['Brand new', 'Used'], done: false);
  const last = (draft: 'A soft black bone straight wig.', question: null, chips: <String>[], done: true);

  testWidgets('tapping an answer sends it and shows the next question with the new draft', (tester) async {
    final r = await open(tester, [first, second, last]);
    expect(r.sent.single, {'title': 'Bone straight wig', 'description': 'soft', 'category': 'physical_goods', 'answers': <Map<String, String?>>[]});
    expect(find.text('A soft bone straight wig.'), findsOneWidget);
    expect(find.text('What colour is it?'), findsOneWidget);
    expect(find.text('Question 1 of up to 5'), findsOneWidget);
    await snap(tester, 'ava_coach');
    await tester.tap(find.byKey(const ValueKey('coach-chip-Black')));
    await settle(tester);
    expect(r.sent[1]['answers'], [{'question': 'What colour is it?', 'answer': 'Black'}]);
    expect(r.sent[1]['draft'], 'A soft bone straight wig.');
    expect(find.text('A soft black bone straight wig.'), findsOneWidget);
    expect(find.text('Is it new or used?'), findsOneWidget);
    expect(find.text('Question 2 of up to 5'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a question can be skipped or answered by typing; when nothing is missing Ava says so', (tester) async {
    final r = await open(tester, [first, second, last]);
    await tester.tap(find.byKey(const Key('coach-skip')));
    await settle(tester);
    expect(r.sent[1]['answers'], [{'question': 'What colour is it?', 'answer': null}]);
    await tester.enterText(find.byKey(const Key('coach-answer')), ' UK used ');
    await settle(tester);
    await tester.tap(find.byKey(const Key('coach-send')));
    await settle(tester);
    expect(r.sent[2]['answers'], [{'question': 'What colour is it?', 'answer': null}, {'question': 'Is it new or used?', 'answer': 'UK used'}]);
    expect(find.byKey(const Key('coach-done')), findsOneWidget);
    expect(find.byKey(const Key('coach-question')), findsNothing);
  });

  testWidgets('the description can be used at any step', (tester) async {
    final r = await open(tester, [first]);
    await tester.tap(find.byKey(const Key('coach-use')));
    await settle(tester);
    expect(r.used, ['A soft bone straight wig.']);
    expect(find.byType(AvaListingCoachSheet), findsNothing);
  });

  testWidgets('when Ava cannot answer the seller is told and can try again', (tester) async {
    await open(tester, const [], fails: true);
    expect(find.byKey(const Key('coach-retry')), findsOneWidget);
    expect(find.byKey(const Key('coach-use')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
