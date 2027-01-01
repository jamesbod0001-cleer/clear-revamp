import 'dart:async';

import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/ui/profile/manage_notifications/widgets/manage_notifications_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

/// Holds each save until the test lets it finish, and then keeps what was saved, as the server would.
class _Repo extends Fake implements GrowthRepository {
  Completer<bool>? save;
  final events = {'delivery': false, 'chat': true, 'offers': false};
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    if (!action.startsWith('notification') && action != 'shopRemindersSet') return const Success(<String, dynamic>{});
    save = Completer<bool>();
    if (!await save!.future) return Failure(UnknownDataFailure(message: 'Could not save'));
    if (action == 'notificationEventSet') events[payload['key'] as String] = payload['enabled'] as bool;
    return const Success(<String, dynamic>{});
  }
}

SwitchListTile _delivery(WidgetTester tester) => tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-event-delivery')));

Future<_Repo> _pump(WidgetTester tester) async {
  final repo = _Repo();
  await pumpScreen(tester, const ManageNotificationsScreen(), size: const Size(390, 1600), overrides: [
    growthRepositoryProvider.overrideWithValue(repo),
    notificationSettingsProvider.overrideWith((ref) async => NotificationSettings(const {'push': false, 'email': true, 'sms': false}, const {'push': false, 'email': true, 'sms': false}, events: {...repo.events})),
  ]);
  await tester.pump();
  return repo;
}

void main() {
  testWidgets('a notification switch moves at once while it saves, and stays once saved', (tester) async {
    final repo = await _pump(tester);
    expect(_delivery(tester).value, isFalse);
    await tester.tap(find.byKey(const ValueKey('notification-event-delivery')));
    await tester.pump();
    expect(_delivery(tester).value, isTrue, reason: 'shown on before the server answers');
    repo.save!.complete(true);
    await tester.pumpAndSettle();
    expect(_delivery(tester).value, isTrue);
  });

  testWidgets('a notification switch goes back when the save fails', (tester) async {
    final repo = await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('notification-event-delivery')));
    await tester.pump();
    expect(_delivery(tester).value, isTrue);
    repo.save!.complete(false);
    await tester.pumpAndSettle();
    expect(_delivery(tester).value, isFalse, reason: 'back to what the server has');
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
