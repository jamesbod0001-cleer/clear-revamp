import 'package:cleer/domain/providers/page_notes_store.dart';
import 'package:cleer/ui/common/page_note.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  Future<Map<String, String>> open(WidgetTester tester, {Map<String, String>? saved, bool broken = false}) async {
    final store = saved ?? <String, String>{};
    await pumpScreen(
      tester,
      Scaffold(
        appBar: AppBar(title: const Text('My shop'), actions: const [PageNoteHelpButton(id: 'shop')]),
        body: const Padding(padding: EdgeInsets.all(16), child: Column(children: [PageNote(id: 'shop', text: 'This is your shop.'), Text('rest of page')])),
      ),
      size: const Size(430, 400),
      overrides: [
        localFlagsProvider.overrideWithValue(LocalFlags(
          read: (key) async => broken ? throw StateError('no storage') : store[key],
          write: (key, value) async => broken ? throw StateError('no storage') : store[key] = value,
        )),
      ],
    );
    await settle(tester);
    return store;
  }

  testWidgets('the note shows first; closing hides it and remembers; the ? brings it back', (tester) async {
    final store = await open(tester);
    expect(find.text('This is your shop.'), findsOneWidget);
    expect(find.byKey(const ValueKey('page-note-help-shop')), findsNothing);
    await snap(tester, 'page_note');

    await tester.tap(find.byKey(const ValueKey('page-note-close-shop')));
    await settle(tester);
    expect(find.text('This is your shop.'), findsNothing);
    expect(store['page_notes_hidden'], 'shop');

    await tester.tap(find.byKey(const ValueKey('page-note-help-shop')));
    await settle(tester);
    expect(find.text('This is your shop.'), findsOneWidget);
    expect(store['page_notes_hidden'], '');
  });

  testWidgets('a note closed before stays closed, alongside others', (tester) async {
    await open(tester, saved: {'page_notes_hidden': 'tools,shop'});
    expect(find.text('This is your shop.'), findsNothing);
    expect(find.byKey(const ValueKey('page-note-help-shop')), findsOneWidget);
  });

  testWidgets('when nothing can be remembered the note still shows and still closes', (tester) async {
    await open(tester, broken: true);
    expect(find.text('This is your shop.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('page-note-close-shop')));
    await settle(tester);
    expect(find.text('This is your shop.'), findsNothing);
  });
}
