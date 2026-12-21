// Svc-6 (the customer's 4-digit service code) and Biz-Bookings (the shop's no-show setting), in preview and with
// real data from the backend.
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/domain/providers/service/service_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/service/service_booking_screens.dart';
import 'package:cleer/ui/service/service_code_card.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider, storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _Profile extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

/// The backend's growth actions: an answer, or a refusal with a code and message.
class _Growth extends Fake implements GrowthRepository {
  _Growth(this.answers, {this.refusals = const {}});
  final Map<String, Object> answers;
  final Map<String, (String, String)> refusals;
  final calls = <String, Map<String, dynamic>>{};
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls[action] = payload;
    final no = refusals[action];
    if (no != null) return Failure(DataFailure.unknown(code: no.$1, message: no.$2));
    return Success(answers[action] ?? const {'ok': true});
  }
}

/// The seller's shop, saved by storefront-action update.
class _Shop extends Fake implements StorefrontRepository {
  _Shop(this.store);
  Storefront store;
  final updates = <Map<String, dynamic>>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    if (action != 'update') return Failure(const DataFailure.unknown(code: 'UNKNOWN_ACTION'));
    updates.add(payload);
    store = Storefront(
      id: store.id, ownerId: store.ownerId, handle: store.handle, name: store.name, status: store.status,
      bookingNoShowOff: payload['bookingNoShowOff'] as bool? ?? store.bookingNoShowOff,
    );
    return const Success({'ok': true});
  }
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];
List<Override> _real(_Growth growth) => [
      guestModeProvider.overrideWith(_GuestOff.new),
      userProfileProvider.overrideWith(_Profile.new),
      growthRepositoryProvider.overrideWithValue(growth),
    ];

DeskRow _row({int? noShow = 45}) => DeskRow(
      id: 'deal-1', code: 'K2', at: DateTime.now().subtract(const Duration(minutes: 20)), kind: 'BOOKING', item: 'Braids',
      customer: 'Kemi', amount: 8000, paid: true, state: DeskState.confirmed, noShowMinutes: noShow,
    );

void main() {
  testWidgets('Svc-6 in preview: a wrong code is refused and the sample code is accepted', (tester) async {
    await pumpScreen(tester, SvcCollectScreen(row: SvcSamples.desk().first), overrides: _guest);
    final name = SvcSamples.desk().first.customer!;
    expect(find.text(tr.svcCodeHow(name)), findsOneWidget);
    await tester.tap(find.byKey(const Key('svc-collect')));
    await settle(tester);
    expect(find.text(tr.svcCodeEnterAll), findsOneWidget);
    await tester.enterText(find.byKey(const Key('svc-code-field')), '0000');
    await tester.tap(find.byKey(const Key('svc-collect')));
    await settle(tester);
    expect(find.text(tr.svcCodeWrong(name)), findsOneWidget);
    await tester.enterText(find.byKey(const Key('svc-code-field')), SvcSamples.serviceCode);
    await tester.tap(find.byKey(const Key('svc-collect')));
    await settle(tester);
    expect(find.byKey(const Key('svc-code-accepted')), findsOneWidget);
    expect(find.byKey(const Key('svc-collect')), findsNothing);
  });

  testWidgets('Svc-6 for a signed-in seller sends the typed code to the backend and shows its answer', (tester) async {
    final growth = _Growth(const {'enterServiceCode': {'ok': true, 'releaseEligibleAt': '2026-12-20T12:00:00.000Z'}});
    await pumpScreen(tester, SvcCollectScreen(row: _row()), overrides: _real(growth));
    // The no-show line uses the wait this customer agreed to, not the default.
    expect(find.text(tr.svcNoShowHow(CleerRules.bookingNoShowPercent, 45)), findsOneWidget);
    await tester.enterText(find.byKey(const Key('svc-code-field')), '4821');
    await tester.tap(find.byKey(const Key('svc-collect')));
    await settle(tester);
    expect(growth.calls['enterServiceCode'], {'agreementId': 'deal-1', 'code': '4821'});
    expect(find.byKey(const Key('svc-code-accepted')), findsOneWidget);
    expect(find.text(tr.svcCodeAccepted('Kemi')), findsOneWidget);
  });

  testWidgets('Svc-6 shows the backend’s refusal for a wrong code, and hides the no-show line without terms', (tester) async {
    final growth = _Growth(const {}, refusals: const {'enterServiceCode': ('WRONG_CODE', 'That code is not correct. 4 tries left.')});
    await pumpScreen(tester, SvcCollectScreen(row: _row(noShow: null)), overrides: _real(growth));
    expect(find.text(tr.svcDidntCome('Kemi')), findsNothing);
    await tester.enterText(find.byKey(const Key('svc-code-field')), '1111');
    await tester.tap(find.byKey(const Key('svc-collect')));
    await settle(tester);
    expect(growth.calls['enterServiceCode']?['code'], '1111');
    expect(find.text(failureText(const DataFailure.unknown(code: 'WRONG_CODE', message: 'That code is not correct. 4 tries left.'))), findsOneWidget);
    expect(find.byKey(const Key('svc-code-accepted')), findsNothing);
    expect(find.text(tr.svcNoCode), findsOneWidget, reason: 'the seller can still mark it finished without a code');
  });

  testWidgets('the customer sees their code only after tapping Show, fetched for this deal', (tester) async {
    final growth = _Growth(const {'serviceCode': {'code': '0427', 'expiresAt': '2026-12-23T10:00:00.000Z'}});
    await pumpScreen(tester, const Scaffold(body: ServiceCodeCard(agreementId: 'deal-1', sellerName: 'Sunny')), overrides: _real(growth));
    expect(find.text(tr.svcYourCodeHow('Sunny')), findsOneWidget);
    expect(find.text('0427'), findsNothing);
    expect(growth.calls, isEmpty);
    await tester.tap(find.byKey(const Key('service-code-show')));
    await settle(tester);
    expect(growth.calls['serviceCode'], {'agreementId': 'deal-1'});
    expect(find.text('0427'), findsOneWidget);
  });

  test('only the customer of a paid one-off service gets the code card', () {
    final deal = Agreement(
      id: 'deal-1', shortCode: 'K2', amount: 8000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.servicesWork, description: 'Braids', initiatorRole: InitiatorRole.sender,
      status: AgreementStatus.inProgress, senderId: 'buyer', recipientId: 'seller',
    );
    expect(showsServiceCode(deal, 'buyer'), isTrue);
    expect(showsServiceCode(deal, 'seller'), isFalse);
    expect(showsServiceCode(deal.copyWith(category: AgreementCategory.physicalGoods), 'buyer'), isFalse);
    expect(showsServiceCode(deal.copyWith(status: AgreementStatus.readyForRelease), 'buyer'), isFalse);
    expect(showsServiceCode(deal.copyWith(disbursementType: DisbursementType.milestones), 'buyer'), isFalse);
  });

  Finder noShowSwitch() => find.descendant(of: find.byKey(const Key('svc-no-show-switch')), matching: find.byType(Switch));

  testWidgets('Biz-Bookings in preview: the no-show switch changes on screen only', (tester) async {
    await pumpScreen(tester, const SvcBookingsScreen(), overrides: _guest, size: const Size(390, 1400));
    expect(find.text(tr.svcNoShowKeepSub(CleerRules.bookingNoShowWait.inMinutes)), findsOneWidget);
    await tester.tap(noShowSwitch());
    await settle(tester);
    expect(find.text(tr.svcNoShowOffSub), findsOneWidget);
  });

  testWidgets('Biz-Bookings for a signed-in seller shows the shop’s setting and saves changes to the shop', (tester) async {
    final shop = _Shop(const Storefront(id: 'shop', ownerId: 'u1', handle: 'sunny', name: 'Sunny Cuts', status: 'LIVE', bookingNoShowOff: true));
    final growth = _Growth(const {'serviceDay': {'rows': <Object>[]}, 'bookingReminderSettings': {'enabled': true}});
    await pumpScreen(tester, const SvcBookingsScreen(), size: const Size(390, 1400), overrides: [
      ..._real(growth),
      storefrontRepositoryProvider.overrideWithValue(shop),
      myStorefrontProvider.overrideWith((ref) async => shop.store),
    ]);
    expect(find.text(tr.svcNoShowOffSub), findsOneWidget, reason: 'the shop has it off');
    expect(tester.widget<Switch>(noShowSwitch()).value, isFalse);
    await tester.tap(noShowSwitch());
    await settle(tester);
    expect(shop.updates.last, {'bookingNoShowOff': false});
    expect(find.text(tr.svcNoShowKeepSub(CleerRules.bookingNoShowWait.inMinutes)), findsOneWidget);
    expect(find.text(tr.svcNoShowSaved), findsOneWidget);
    await tester.tap(noShowSwitch());
    await settle(tester);
    expect(shop.updates.last, {'bookingNoShowOff': true});
    expect(find.text(tr.svcNoShowOffSub), findsOneWidget);
  });
}
