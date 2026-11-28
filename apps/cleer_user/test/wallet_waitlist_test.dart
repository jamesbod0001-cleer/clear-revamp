import 'package:cleer/ui/common/proto_page.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/wallet/widgets/wallet_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _WalletProfile extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

class _Waitlist extends Fake implements GrowthRepository {
  bool joined = false;
  bool rejectSave = true;

  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    if (action == 'walletWaitlist' && !rejectSave) joined = true;
    return Success({'joined': joined});
  }
}

void main() {
  testWidgets('wallet only confirms a saved waitlist entry', (tester) async {
    final repository = _Waitlist();
    await pumpScreen(tester, const WalletComingSoonScreen(), overrides: [
      userProfileProvider.overrideWith(_WalletProfile.new),
      growthRepositoryProvider.overrideWithValue(repository),
    ]);

    final join = find.text('Notify me when it launches');
    await tester.ensureVisible(join);
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(find.text('You’ll be notified at launch'), findsNothing);

    repository.rejectSave = false;
    await tester.tap(join);
    await tester.pumpAndSettle();
    final joined = find.text('You’ll be notified at launch');
    expect(joined, findsOneWidget);
    expect(
      tester.widget<ProtoButton>(
        find.ancestor(of: joined, matching: find.byType(ProtoButton)),
      ).onTap,
      isNull,
    );
  });
}
