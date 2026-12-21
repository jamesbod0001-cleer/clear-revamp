import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy2.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/home/reminders/reminders_screen.dart';
import 'package:cleer/ui/storefront/widgets/wanted_near_you_screen.dart'
    show wantedNearYouProvider;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

final _now = DateTime.now();
final _sample = SampleData.ongoingAgreements.first;
final _me = SampleData.guestUser.copyWith(id: 'me');

Agreement _deal(
  String id,
  AgreementStatus status, {
  bool buyer = true,
  DateTime? checkEnds,
  DateTime? due,
  String? stage,
  DateTime? stageAt,
}) => _sample.copyWith(
  id: id,
  description: 'Deal $id',
  amount: 20000,
  status: status,
  senderId: buyer ? 'me' : 'other',
  recipientId: buyer ? 'other' : 'me',
  sender: null,
  recipient: null,
  releaseEligibleAt: checkEnds,
  expectedReleaseDate: due,
  activeMilestoneName: stage,
  activeMilestoneExpectedReleaseDate: stageAt,
  activeMilestoneAmount: stage == null ? null : 8000,
);

class _Guest extends GuestMode {
  _Guest(this.on);
  final bool on;
  @override
  bool build() => on;
}

class _User extends UserProfile {
  @override
  Future<User?> build() async => _me;
}

class _Deals extends UserOngoingAgreements {
  _Deals(this.deals);
  final List<Agreement> deals;
  @override
  Future<List<Agreement>> build() async => deals;
}

class _Repo extends Fake implements GrowthRepository {
  _Repo([this.suggestions = const []]);
  final List<Map<String, dynamic>> suggestions;
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    calls.add((action, payload));
    if (action == 'reminderSuggestions') {
      return Success({'on': true, 'items': suggestions});
    }
    return Success({
      'reminders': {'suggestions': payload['enabled'], 'quietHours': true},
    });
  }
}

void main() {
  test(
    'open deals: the check window counts down, stages and due dates follow, soonest first',
    () {
      final list = dealReminders(
        [
          _deal(
            'a',
            AgreementStatus.funded,
            due: _now.add(const Duration(days: 4)),
          ),
          _deal(
            'b',
            AgreementStatus.readyForRelease,
            checkEnds: _now.add(const Duration(hours: 22)),
          ),
          _deal(
            'c',
            AgreementStatus.inProgress,
            buyer: false,
            stage: 'Fitting',
            stageAt: _now.add(const Duration(days: 1)),
          ),
          _deal(
            'd',
            AgreementStatus.readyForRelease,
            buyer: false,
            checkEnds: _now.add(const Duration(hours: 5)),
          ), // the seller has nothing to check
          _deal(
            'e',
            AgreementStatus.funded,
            due: _now.subtract(const Duration(days: 1)),
          ), // past
          _deal(
            'f',
            AgreementStatus.released,
            due: _now.add(const Duration(days: 1)),
          ), // finished
        ],
        'me',
        _now,
      );
      expect([for (final r in list) r.agreementId], ['b', 'c', 'a']);
      expect(list.first.title, tr.buy2RemCheck('Deal b'));
      expect(list.first.countdown, isTrue);
      expect(list[1].sub, tr.buy2RemStageSub('Deal c', naira(8000)));
      expect(list[2].sub, startsWith(tr.buy2RemDueBuyer('').trim()));
    },
  );

  test(
    'listings to restock: sold out first, then those at or under the low-stock mark',
    () {
      const shop = Storefront(
        id: 's',
        ownerId: 'me',
        handle: 'h',
        name: 'Shop',
        status: 'LIVE',
        listings: [
          StoreListing(
            id: '1',
            title: 'A',
            price: 1,
            category: 'physical_goods',
            stock: 3,
          ),
          StoreListing(
            id: '2',
            title: 'B',
            price: 1,
            category: 'physical_goods',
            stock: 0,
          ),
          StoreListing(
            id: '3',
            title: 'C',
            price: 1,
            category: 'physical_goods',
            stock: 9,
          ),
          StoreListing(
            id: '4',
            title: 'D',
            price: 1,
            category: 'service_work',
            stock: 0,
          ),
          StoreListing(
            id: '5',
            title: 'E',
            price: 1,
            category: 'physical_goods',
          ),
        ],
      );
      expect([for (final l in listingsToRestock(shop)) l.id], ['2', '1']);
      expect(CleerRules.lowStockAt, 3);
    },
  );

  testWidgets(
    'a seller sees their deals, what to restock and buyers looking, and switches save',
    (tester) async {
      final repo = _Repo();
      const shop = Storefront(
        id: 's',
        ownerId: 'me',
        handle: 'h',
        name: 'Shop',
        status: 'LIVE',
        listings: [
          StoreListing(
            id: 'rice',
            title: 'Rice, 50kg bag',
            price: 84000,
            category: 'physical_goods',
            stock: 2,
          ),
        ],
      );
      await pumpScreen(
        tester,
        const RemindersScreen(),
        size: const Size(390, 1600),
        overrides: [
          guestModeProvider.overrideWith(() => _Guest(false)),
          userProfileProvider.overrideWith(_User.new),
          userOngoingAgreementsProvider.overrideWith(
            () => _Deals([
              _deal(
                'b',
                AgreementStatus.readyForRelease,
                checkEnds: _now.add(const Duration(hours: 22, minutes: 30)),
              ),
            ]),
          ),
          myStorefrontProvider.overrideWith((ref) async => shop),
          wantedNearYouProvider.overrideWith(
            (ref) async => {
              'posts': [
                {'id': 'p1'},
                {'id': 'p2'},
                {
                  'id': 'p3',
                  'myOffer': {'price': 1},
                },
              ],
            },
          ),
          notificationSettingsProvider.overrideWith(
            (ref) async =>
                const NotificationSettings({'push': true}, {'push': true}),
          ),
          growthRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rem-deal-b')), findsOneWidget);
      expect(find.text(tr.buy2HoursLeft(22)), findsOneWidget);
      expect(find.text(tr.buy2RemDates), findsNothing);
      expect(find.text(tr.buy2RemLow('Rice, 50kg bag')), findsOneWidget);
      expect(find.text(tr.buy2RemWanted(2)), findsOneWidget);
      expect(
        find.text(tr.buy2RemFooter(CleerRules.suggestionsPerDay)),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('rem-suggestions')));
      await tester.pumpAndSettle();
      final saved = repo.calls.where((c) => c.$1 == 'reminderSet');
      expect(saved.single.$2, {'key': 'suggestions', 'enabled': false});
    },
  );

  test(
    'a suggestion reads as the design: where, how often or when last, and when',
    () {
      final cut = suggestionRow({
        'kind': 'repeat',
        'title': 'Haircut',
        'storeName': 'Sunny Cuts',
        'category': 'service_work',
        'everyWeeks': 3,
        'nextAt': _now.add(const Duration(days: 2)).toIso8601String(),
      }, _now);
      expect(cut, (
        title: tr.buy2RemAtStore('Haircut', 'Sunny Cuts'),
        sub: tr.buy2RemEveryVisit(3),
        tag: tr.buy2RemThisWeek,
      ));
      expect(cut.title, 'Haircut at Sunny Cuts');
      expect(cut.sub, 'You usually go every 3 weeks');
      final cake = suggestionRow({
        'kind': 'anniversary',
        'title': 'Cake',
        'storeName': 'Bimbo',
        'category': 'physical_goods',
        'nextAt': _now.add(const Duration(days: 10)).toIso8601String(),
      }, _now);
      expect(cake, (
        title: 'Cake from Bimbo',
        sub: 'You ordered this last year',
        tag: 'In 2 weeks',
      ));
      expect(
        suggestionRow({
          'kind': 'repeat',
          'title': 'Rice',
          'storeName': 'Halima',
          'everyWeeks': 1,
          'nextAt': _now.toIso8601String(),
        }, _now).sub,
        'You usually order this every week',
      );
    },
  );

  testWidgets(
    'a signed-in buyer sees their own dates, and turning suggestions off hides them',
    (tester) async {
      final repo = _Repo([
        {
          'kind': 'repeat',
          'agreementId': 'cut-3',
          'title': 'Haircut',
          'storeName': 'Sunny Cuts',
          'category': 'service_work',
          'everyWeeks': 3,
          'nextAt': _now.add(const Duration(days: 2)).toIso8601String(),
        },
        {
          'kind': 'anniversary',
          'agreementId': 'cake-1',
          'title': 'Cake',
          'storeName': 'Bimbo',
          'category': 'physical_goods',
          'nextAt': _now.add(const Duration(days: 10)).toIso8601String(),
        },
      ]);
      await pumpScreen(
        tester,
        const RemindersScreen(),
        size: const Size(390, 1600),
        overrides: [
          guestModeProvider.overrideWith(() => _Guest(false)),
          userProfileProvider.overrideWith(_User.new),
          userOngoingAgreementsProvider.overrideWith(() => _Deals(const [])),
          myStorefrontProvider.overrideWith((ref) async => null),
          notificationSettingsProvider.overrideWith(
            (ref) async =>
                const NotificationSettings({'push': true}, {'push': true}),
          ),
          growthRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await tester.pumpAndSettle();
      expect(repo.calls.first.$1, 'reminderSuggestions');
      expect(find.text(tr.buy2RemDates), findsOneWidget);
      expect(find.byKey(const Key('rem-suggest-cut-3')), findsOneWidget);
      expect(find.text('Haircut at Sunny Cuts'), findsOneWidget);
      expect(find.text('You usually go every 3 weeks'), findsOneWidget);
      expect(find.text(tr.buy2RemThisWeek), findsOneWidget);
      expect(find.text('Cake from Bimbo'), findsOneWidget);
      expect(find.text('You ordered this last year'), findsOneWidget);
      expect(find.text('In 2 weeks'), findsOneWidget);
      expect(find.text(SampleBuy2.suggestions().first.title), findsNothing);
      await tester.tap(find.byKey(const Key('rem-suggestions')));
      await tester.pumpAndSettle();
      expect(find.text(tr.buy2RemDates), findsNothing);
    },
  );

  testWidgets(
    'a signed-in buyer with nothing to suggest sees no dates section',
    (tester) async {
      await pumpScreen(
        tester,
        const RemindersScreen(),
        size: const Size(390, 1600),
        overrides: [
          guestModeProvider.overrideWith(() => _Guest(false)),
          userProfileProvider.overrideWith(_User.new),
          userOngoingAgreementsProvider.overrideWith(() => _Deals(const [])),
          myStorefrontProvider.overrideWith((ref) async => null),
          notificationSettingsProvider.overrideWith(
            (ref) async =>
                const NotificationSettings({'push': true}, {'push': true}),
          ),
          growthRepositoryProvider.overrideWithValue(_Repo()),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text(tr.buy2RemDates), findsNothing);
    },
  );

  testWidgets('the preview shows sample dates and seller nudges', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const RemindersScreen(),
      size: const Size(390, 1600),
      overrides: [guestModeProvider.overrideWith(() => _Guest(true))],
    );
    await tester.pumpAndSettle();
    expect(find.text(tr.buy2RemDates), findsOneWidget);
    expect(find.text(SampleBuy2.suggestions().first.title), findsOneWidget);
    expect(find.text(tr.buy2RemLow(SampleBuy2.lowStock.title)), findsOneWidget);
    await tester.tap(find.byKey(const Key('rem-suggestions')));
    await tester.pumpAndSettle();
    expect(find.text(tr.buy2RemDates), findsNothing);
  });
}
