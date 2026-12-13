import 'dart:io';

import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Something a screen reads once about one deal, and something it reads once about the whole account.
var _dealReads = 0, _accountReads = 0;
final _aboutDeal = FutureProvider.autoDispose.family<int, String>((ref, agreementId) async {
  rereadOnChange(ref, agreementId: agreementId);
  return ++_dealReads;
});
final _aboutAccount = FutureProvider.autoDispose<int>((ref) async {
  rereadOnChange(ref);
  return ++_accountReads;
});

void main() {
  setUp(() {
    _dealReads = 0;
    _accountReads = 0;
  });

  Future<ProviderContainer> open(WidgetTester tester) async {
    final box = ProviderContainer();
    addTearDown(box.dispose);
    addTearDown(() => tester.pump(CleerRules.rereadWait * 2)); // let a waiting re-read finish before the test ends
    box.listen(_aboutDeal('deal-1'), (_, _) {});
    box.listen(_aboutAccount, (_, _) {});
    await tester.pump();
    expect((_dealReads, _accountReads), (1, 1));
    return box;
  }

  testWidgets('a change pushed by the server for this deal is read once, however many pushes arrive together', (tester) async {
    await open(tester);
    serverChangedForTest({'kind': 'Agreement', 'agreementId': 'deal-1'});
    serverChangedForTest({'kind': 'StatusHistory', 'agreementId': 'deal-1'});
    serverChangedForTest({'kind': 'Activity', 'entityId': 'deal-1'});
    await tester.pump(CleerRules.rereadWait - const Duration(milliseconds: 100));
    expect(_dealReads, 1, reason: 'still waiting for the burst to finish');
    await tester.pump(const Duration(milliseconds: 200));
    expect(_dealReads, 2);
    expect(_accountReads, 2, reason: 'account-wide things read again on any change');
  });

  testWidgets('a change to another deal leaves this deal alone', (tester) async {
    await open(tester);
    serverChangedForTest({'kind': 'Agreement', 'agreementId': 'deal-2'});
    await tester.pump(CleerRules.rereadWait + const Duration(milliseconds: 100));
    expect(_dealReads, 1);
    expect(_accountReads, 2);
  });

  testWidgets('when the live connection comes back, everything is read again in case a push was missed', (tester) async {
    await open(tester);
    serverChangedForTest({'kind': 'RECONNECTED'});
    await tester.pump(CleerRules.rereadWait + const Duration(milliseconds: 100));
    expect((_dealReads, _accountReads), (2, 2));
  });

  testWidgets('a change made on this device is read again without waiting for the server', (tester) async {
    await open(tester);
    dealTouched('deal-1');
    await tester.pump(CleerRules.rereadWait + const Duration(milliseconds: 100));
    expect((_dealReads, _accountReads), (2, 2));
  });

  testWidgets('with nothing changing, nothing is read again: an idle screen uses no data', (tester) async {
    await open(tester);
    await tester.pump(const Duration(minutes: 30));
    expect((_dealReads, _accountReads), (1, 1));
  });

  test('every action listed as changing a deal is one the server knows, and none is a read', () {
    final server = [
      for (final dir in ['../../amplify/functions/growth-action', '../../amplify/functions/shared'])
        for (final f in Directory(dir).listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.ts') && !f.path.endsWith('.test.ts')) f.readAsStringSync(),
    ].join('\n');
    for (final action in dealChangingActions) {
      expect(server.contains("'$action'"), isTrue, reason: '$action is not a server action');
    }
    // Reads the deal screens make. If one were listed, a screen that reads on change would read without end.
    for (final read in ['cancelOptions', 'refundStatus', 'paymentIssue', 'payoutFailure', 'moneyComing', 'depositNoShow',
      'trustedForAgreement', 'completedDealRatingStatus', 'counterpartyRecord', 'linkStatus', 'receipt']) {
      expect(dealChangingActions.contains(read), isFalse, reason: '$read is a read');
    }
  });
}
