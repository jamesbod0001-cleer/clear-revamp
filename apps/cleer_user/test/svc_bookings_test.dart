import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/domain/providers/service/service_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/service/service_booking_screens.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

/// The backend's answers, and what the screens asked it.
class _Growth extends Fake implements GrowthRepository {
  _Growth(this.answers);
  final Map<String, Object> answers;
  final calls = <String, Map<String, dynamic>>{};
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls[action] = payload;
    return Success(answers[action] ?? const {'enabled': true});
  }
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];

void main() {
  testWidgets('Svc-5 Today in preview: who is coming, who paid, the money waiting, then Svc-6 finish', (tester) async {
    await pumpScreen(tester, const SvcTodayScreen(), overrides: _guest);
    final today = deskSpan(DeskWindow.today, DateTime.now());
    final rows = [for (final r in SvcSamples.desk()) if (!r.at.isBefore(today.from) && r.at.isBefore(today.to)) r];
    expect(find.text(tr.svcMoneyWaitingToday), findsOneWidget);
    expect(find.byKey(const Key('svc-today-waiting')), findsOneWidget);
    expect(find.text(naira(rows.fold<double>(0, (t, r) => t + r.amount))), findsOneWidget);
    for (final r in rows) {
      expect(find.text(r.customer!), findsOneWidget);
    }
    expect(find.text(tr.svcNotPaid), findsOneWidget);

    final next = rows.firstWhere((r) => r.paid);
    await tester.tap(find.byKey(const Key('svc-today-start')));
    await settle(tester);
    expect(find.text(tr.svcFinishedWith(next.customer!)), findsOneWidget);
    await tester.tap(find.byKey(const Key('svc-collect')));
    await settle(tester);
    expect(find.byKey(const Key('svc-collect-sent')), findsOneWidget);
  });

  testWidgets('Svc-5 for a signed-in seller shows only the backend rows', (tester) async {
    final at = DateTime.now().add(const Duration(minutes: 5)).toUtc();
    final growth = _Growth({
      'serviceDay': {
        'rows': [
          {'id': 'a1', 'code': 'K2', 'at': at.toIso8601String(), 'kind': 'BOOKING', 'item': 'Braids', 'customer': 'Kemi', 'amount': 5000, 'paid': true, 'state': 'CONFIRMED'},
        ],
      },
    });
    await pumpScreen(tester, const SvcTodayScreen(), overrides: [
      guestModeProvider.overrideWith(_GuestOff.new),
      userProfileProvider.overrideWith(_Profile.new),
      growthRepositoryProvider.overrideWithValue(growth),
    ]);
    expect(find.text('Kemi'), findsOneWidget);
    expect(find.text(naira(5000)), findsOneWidget);
    for (final r in SvcSamples.desk()) {
      expect(find.text(r.customer!), findsNothing);
    }
    expect(growth.calls['serviceDay']?['from'], isNotNull);
    expect(find.text(tr.svcIsHereStart('Kemi')), findsOneWidget);
  });

  testWidgets('Biz-Bookings in preview: windows, reminders and the no-show rule from CleerRules', (tester) async {
    await pumpScreen(tester, const SvcBookingsScreen(), overrides: _guest);
    expect(find.text(tr.svcWindowToday), findsOneWidget);
    expect(find.text(tr.svcNoShowKeep(CleerRules.bookingNoShowPercent)), findsOneWidget);
    expect(find.text(tr.svcRemindDayBefore), findsOneWidget);
    await tester.tap(find.text(tr.svcWindowAll));
    await settle(tester);
    expect(find.text(tr.svcShareBookingLink), findsOneWidget);
  });

  testWidgets('Svc-8 My money in preview shows today, the week, the bank and what is held', (tester) async {
    await pumpScreen(tester, const SvcMoneyScreen(), overrides: _guest);
    final m = SvcSamples.money();
    expect(find.text(naira(m.madeToday)), findsOneWidget);
    expect(find.text(naira(m.held)), findsOneWidget);
    expect(find.text(tr.svcThisWeekLine(naira(m.madeWeek), m.customersWeek)), findsOneWidget);
    expect(find.text(tr.svcMon), findsOneWidget);
  });

  testWidgets('Svc-4: pick a style, then a time, then book and pay', (tester) async {
    await pumpScreen(tester, const SvcBookPreviewScreen(), overrides: _guest, size: const Size(390, 1400));
    final style = SvcSamples.prices[1];
    await tester.tap(find.byKey(Key('svc-style-${style.title}')));
    await settle(tester);
    expect(find.text(tr.svcPickTime), findsOneWidget);
    final slot = SvcSamples.appointments().firstWhere((s) => s.title == style.title);
    await tester.tap(find.byKey(Key('svc-slot-${slot.id}')));
    await settle(tester);
    expect(find.text(tr.svcBookAndPay(naira(style.price))), findsOneWidget);
    expect(find.text(tr.svcBookPayNote(naira(style.price), SvcSamples.storeName)), findsOneWidget);
    await tester.tap(find.byKey(const Key('svc-walk-in')));
    await settle(tester);
    expect(find.text(tr.svcWalkInNote(SvcSamples.storeName)), findsOneWidget);
  });
}
