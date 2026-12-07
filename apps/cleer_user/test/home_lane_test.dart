import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/home/home/widgets/escrow_summary_card.dart';
import 'package:cleer/ui/home/home/widgets/setup_checklist_card.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/ui/profile/manage_notifications/widgets/manage_notifications_screen.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

int _doneRows(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .where((t) => t.style?.decoration == TextDecoration.lineThrough)
    .length;

void main() {
  test('the level shown follows the backend rule, not the completed count alone', () {
    // 30 completed with a lost dispute is still Bronze; 50 completed on a phone-only account is Silver.
    expect(cleerLevelFor(completed: 30, lostDisputes: 1, tier: KycTier.nin), CleerLevel.bronze);
    expect(cleerLevelFor(completed: 30, lostDisputes: 0, tier: KycTier.phone), CleerLevel.silver);
    expect(cleerLevelFor(completed: 50, lostDisputes: 0, tier: KycTier.phone), CleerLevel.silver);
    expect(cleerLevelFor(completed: 50, lostDisputes: 1, tier: KycTier.phone), CleerLevel.bronze);
    expect(cleerLevelFor(completed: 50, lostDisputes: 1, tier: KycTier.nin), CleerLevel.gold);
    expect(cleerLevelFor(completed: 200, lostDisputes: 0, tier: KycTier.nin), CleerLevel.gold);
    expect(cleerLevelFor(completed: 200, lostDisputes: 0, tier: KycTier.business), CleerLevel.platinum);
    // No completed transaction means no level yet (Bronze needs 1+), whatever the verification.
    expect(cleerLevelFor(completed: 0, lostDisputes: 0, tier: KycTier.business), isNull);
    expect(cleerLevelFor(completed: 1, lostDisputes: 0, tier: KycTier.phone), CleerLevel.bronze);
    const unverified = StorefrontEligibility(eligible: false, ninVerified: false, completedCount: 60, trustScore: 80, lostDisputes: 0, missing: []);
    expect(cleerLevelOf(unverified, null), CleerLevel.silver);
    expect(cleerLevelOf(unverified, KycTier.nin), CleerLevel.gold);
    expect(cleerLevelOf(null, null), isNull);
  });

  testWidgets('in a browser the push switch is off and explains why', (tester) async {
    await pumpScreen(tester, const ManageNotificationsScreen(), overrides: [
      pushSupportedProvider.overrideWithValue(false),
      notificationSettingsProvider.overrideWith((ref) async => const NotificationSettings({'push': true, 'email': false, 'sms': false}, {'push': true, 'email': true, 'sms': true})),
    ]);
    await tester.pumpAndSettle();
    final push = tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-push')));
    expect(push.value, isFalse);
    expect(push.onChanged, isNull);
    expect(find.text(tr.pushOnlyInMobileApp), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-email'))).onChanged, isNotNull);
  });

  testWidgets('the notifications step ticks once the phone has allowed push alerts', (tester) async {
    for (final granted in [false, true]) {
      await pumpScreen(tester, const Scaffold(body: SetupChecklistCard()), overrides: [
        ...guestOverrides,
        pushSupportedProvider.overrideWithValue(true),
        pushPermissionGrantedProvider.overrideWith((ref) async => granted),
      ]);
      await tester.pumpAndSettle();
      final row = tester.widget<Text>(find.text(tr.turnOnNotifications));
      expect(row.style?.decoration == TextDecoration.lineThrough, granted);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('in a browser the notifications step is about email or SMS and ticks when one is on', (tester) async {
    for (final emailOn in [false, true]) {
      await pumpScreen(tester, const Scaffold(body: SetupChecklistCard()), overrides: [
        ...guestOverrides,
        pushSupportedProvider.overrideWithValue(false),
        notificationSettingsProvider.overrideWith((ref) async => NotificationSettings({'push': true, 'email': emailOn, 'sms': false}, const {'push': true, 'email': true, 'sms': false})),
      ]);
      await tester.pumpAndSettle();
      expect(find.text(tr.turnOnNotifications), findsNothing);
      final row = tester.widget<Text>(find.text(tr.setupGetUpdatesTitle));
      expect(row.style?.decoration == TextDecoration.lineThrough, emailOn);
      expect(_doneRows(tester), greaterThanOrEqualTo(emailOn ? 1 : 0));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the summary card offers a retry when its figures could not be read', (tester) async {
    var retried = 0;
    await pumpScreen(tester, Scaffold(body: EscrowSummaryCard(
      currentlyProtectedAmount: 0, trustScore: null, needsActionCount: 0, awaitingOtherPartyCount: 0,
      hasError: true, onRetry: () => retried++)));
    await tester.tap(find.text(tr.tryAgain));
    expect(retried, 1);
  });
}
