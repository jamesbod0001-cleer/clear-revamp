import 'dart:async';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_admin/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

int _loads = 0;
final _who = Provider<String>((_) => 'person ${++_loads}');

void main() {
  testWidgets('a new sign-in never sees what the last person loaded', (tester) async {
    _loads = 0;
    final events = StreamController<AuthHubEvent>();
    await tester.pumpWidget(StaffSessionScope(
      authEvents: events.stream,
      child: Consumer(builder: (_, ref, __) => Text(ref.watch(_who), textDirection: TextDirection.ltr)),
    ));
    expect(find.text('person 1'), findsOneWidget);

    // Signing in does not throw anything away.
    events.add(AuthHubEvent.signedIn(_FakeUser()));
    await tester.pump(); await tester.pump();
    expect(find.text('person 1'), findsOneWidget);

    for (final ended in [AuthHubEvent.signedOut(), AuthHubEvent.sessionExpired()]) {
      final before = _loads;
      events.add(ended);
      await tester.pump(); await tester.pump();
      expect(find.text('person ${before + 1}'), findsOneWidget);
    }
    await events.close();
  });
}

class _FakeUser implements AuthUser {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
