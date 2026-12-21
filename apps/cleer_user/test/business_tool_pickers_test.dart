import 'dart:async';

import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/agreements/widgets/ongoing_agreements_view.dart';
import 'package:cleer/ui/business/tools/real_deal_picker.dart';
import 'package:cleer/ui/business/widgets/business_tools_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _Profile extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

class _Growth extends Fake implements GrowthRepository {
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async => const Success({'enabled': false});
}

class _Deals extends UserOngoingAgreements {
  _Deals(this.items);
  final List<Agreement> items;
  @override
  FutureOr<List<Agreement>> build() => items;
}

final _base = SampleData.ongoingAgreements.first;
Agreement _deal(String id, String what, AgreementStatus status, {AgreementCategory category = AgreementCategory.physicalGoods, DisbursementType type = DisbursementType.oneTime, bool iSell = true}) =>
    _base.copyWith(id: id, description: what, status: status, category: category, disbursementType: type, currency: 'NGN',
        senderId: iSell ? 'buyer' : 'guest', recipientId: iSell ? 'guest' : 'seller', senderName: 'Tolu Ade', recipientName: 'Ada Obi');

final _deals = [
  _deal('g1', 'Human hair wig', AgreementStatus.inProgress),
  _deal('g2', 'Unpaid wig', AgreementStatus.awaitingFunding),
  _deal('b1', 'Phone I bought', AgreementStatus.funded, iSell: false),
  _deal('s1', 'Logo design', AgreementStatus.inProgress, category: AgreementCategory.servicesWork),
  _deal('m1', 'Kitchen fit-out', AgreementStatus.inProgress, category: AgreementCategory.servicesWork, type: DisbursementType.milestones),
];

final _overrides = [
  guestModeProvider.overrideWith(_GuestOff.new),
  userProfileProvider.overrideWith(_Profile.new),
  growthRepositoryProvider.overrideWithValue(_Growth()),
  userOngoingAgreementsProvider.overrideWith(() => _Deals(_deals)),
];

void main() {
  const expected = {
    'track': ['g1'],
    'split': ['g1', 's1'],
    'job': ['m1'],
    'deliver': ['s1', 'm1'],
  };
  for (final e in expected.entries) {
    testWidgets('${e.key} lists only the deals it applies to', (tester) async {
      await pumpScreen(tester, RealDealPickerScreen(toolKey: e.key), size: const Size(390, 1200), overrides: _overrides);
      await tester.pump(const Duration(milliseconds: 200));
      for (final d in _deals) {
        expect(find.byKey(ValueKey('deal-${d.id}')), e.value.contains(d.id) ? findsOneWidget : findsNothing, reason: '${e.key}: ${d.id}');
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('with no matching deals the tool says so instead of showing an empty page', (tester) async {
    await pumpScreen(tester, const RealDealPickerScreen(toolKey: 'job'), overrides: [..._overrides.take(3), userOngoingAgreementsProvider.overrideWith(() => _Deals(const []))]);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('No staged jobs in progress'), findsOneWidget);
  });

  for (final tile in ['Tracking link', 'Split payouts']) {
    testWidgets('Business tools → $tile opens its deal list, not the Agreements page', (tester) async {
      await pumpScreen(tester, const BusinessToolsScreen(), size: const Size(390, 2400), overrides: _overrides);
      await openAllTools(tester);
      await tester.pump(const Duration(milliseconds: 300));
      final t = find.text(tile);
      await tester.ensureVisible(t);
      await tester.tap(t);
      await tester.pumpAndSettle();
      expect(find.byType(RealDealPickerScreen), findsOneWidget);
      expect(find.byType(OngoingAgreementsView), findsNothing);
      if (tile == 'Tracking link') await snap(tester, 'tool_tracking_link');
    });
  }
}
