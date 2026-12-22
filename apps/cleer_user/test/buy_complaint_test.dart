import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/trust/complaint_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Growth extends Fake implements GrowthRepository {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return Success({'reference': 'CMP-7F3K2Q'});
  }
}

void main() {
  testWidgets('a complaint needs a topic and a few words, then shows its number', (tester) async {
    final growth = _Growth();
    await pumpScreen(tester, const ComplaintScreen(), overrides: [growthRepositoryProvider.overrideWithValue(growth)]);
    for (final t in complaintTopics) {
      expect(find.text(complaintTopicLabel(t)), findsOneWidget);
    }
    // The escalation ladder: support, disputes, complaints officer, then the regulators. Times are the app's rules.
    expect(complaintLadder(), hasLength(5));
    expect(find.byKey(const Key('complaint-ladder')), findsOneWidget);
    expect(find.text('A person replies within 1 working day'), findsOneWidget);
    expect(find.textContaining('within 72 hours'), findsOneWidget);
    expect(find.textContaining('resolve it within 14 days'), findsOneWidget);
    expect(find.text(tr.ckxLadderCbn), findsOneWidget);
    expect(find.text(tr.ckxLadderFccpc), findsOneWidget);

    Future<void> send() async {
      await tester.ensureVisible(find.byKey(const Key('complaint-send')));
      await tester.tap(find.byKey(const Key('complaint-send')));
      await tester.pump();
    }

    await send();
    expect(growth.calls, isEmpty, reason: 'nothing chosen yet');

    await tester.tap(find.byKey(const Key('complaint-FEE_OR_REFUND')));
    await tester.enterText(find.byKey(const Key('complaint-text')), 'short');
    await tester.pump();
    expect(find.text(tr.buyComplaintTooShort), findsOneWidget);
    await send();
    expect(growth.calls, isEmpty);

    await tester.enterText(find.byKey(const Key('complaint-text')), 'My refund was ₦500 less than the deal said.');
    await tester.enterText(find.byKey(const Key('complaint-deal')), '2LD5V');
    await tester.pump();
    await send();
    await tester.pump();
    expect(growth.calls.single.$1, 'complaint');
    expect(growth.calls.single.$2, {'topic': 'FEE_OR_REFUND', 'text': 'My refund was ₦500 less than the deal said.', 'dealCode': '2LD5V'});
    expect(find.byKey(const Key('complaint-sent')), findsOneWidget);
    expect(find.text(tr.buyComplaintSentBody('CMP-7F3K2Q')), findsOneWidget);
  });
}
