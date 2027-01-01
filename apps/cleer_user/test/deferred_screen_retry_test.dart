// A deferred screen whose code can't be fetched: the first "Try again" fetches again; if that fails too (a tab
// opened before a new version went out asks for files that are gone), the next tap reloads the page.
import 'package:cleer/ui/core/widgets/deferred_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

void main() {
  testWidgets('first Try again retries, the second reloads the page', (tester) async {
    var loads = 0;
    var reloads = 0;
    await pumpScreen(
      tester,
      DeferredScreen(
        load: () async {
          loads++;
          throw Exception('part file missing');
        },
        builder: () => const Text('loaded'),
        reload: () => reloads++,
      ),
    );
    expect(loads, 1);
    expect(find.byType(FilledButton), findsOneWidget);

    await tester.tap(find.byType(FilledButton));
    await settle(tester);
    expect(loads, 2);
    expect(reloads, 0);

    await tester.tap(find.byType(FilledButton));
    await settle(tester);
    expect(loads, 2);
    expect(reloads, 1);
  });

  testWidgets('a retry that works shows the screen', (tester) async {
    var loads = 0;
    await pumpScreen(
      tester,
      DeferredScreen(
        load: () async {
          if (loads++ == 0) throw Exception('offline');
        },
        builder: () => const Text('loaded'),
        reload: () => fail('should not reload'),
      ),
    );
    await tester.tap(find.byType(FilledButton));
    await settle(tester);
    expect(find.text('loaded'), findsOneWidget);
  });
}
