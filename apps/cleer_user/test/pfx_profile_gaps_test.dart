import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer/domain/providers/security_lock_provider.dart';
import 'package:cleer/domain/providers/security_settings_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/whatsapp/whatsapp_link_provider.dart' show whatsAppStatusProvider;
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/link_locked_view.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/change_password/widgets/change_password_screen.dart';
import 'package:cleer/ui/auth/quick_unlock/widgets/quick_unlock_screen.dart';
import 'package:cleer/ui/profile/manage_notifications/widgets/manage_notifications_screen.dart';
import 'package:cleer/ui/profile/account_security/widgets/change_phone_screen.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/add_bank_account_bottom_sheet.dart' show popularBanks;
import 'package:cleer/ui/profile/profile/widgets/profile_screen.dart';
import 'package:cleer/ui/statements/statement_screens.dart' show receiptDeals;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show Override;

import 'screenshots/harness.dart';

class _Auth extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

const _ada = User(id: 'u1', identityId: 'i1', phoneNumber: '+2348034127790', firstName: 'Ada', lastName: 'Okafor', flutterwaveCustomerId: '', email: 'ada@example.com', isEmailVerified: true);

class _Me extends UserProfile {
  @override
  User build() => _ada;
}

class _Banks extends UserPayoutDestinations {
  @override
  FutureOr<List<PayoutDestination>> build() => const [];
}

class _Links extends UserPaymentLinks {
  @override
  Future<List<PaymentLink>> build() async => const [];
}

class _Actions extends SecuritySettingsActions {
  _Actions(super.ref);
  int refreshes = 0;
  @override
  Future<bool> requestNameRefresh() async {
    refreshes++;
    return false;
  }
}

class _PhoneActions extends SecuritySettingsActions {
  _PhoneActions(super.ref, this.log, {this.refuse = false});
  final List<String> log;
  final bool refuse;
  @override
  Future<void> approvePhoneChange({required String password, required String phone}) async {
    if (refuse) throw StateError('Your password or verification code wasn’t accepted.');
    log.add('approve $phone $password');
  }
}

class _PhoneChange implements PhoneChangeService {
  _PhoneChange(this.log);
  final List<String> log;
  @override
  Future<void> request(String phone) async => log.add('request $phone');
  @override
  Future<void> resend() async => log.add('resend');
  @override
  Future<void> confirm(String code) async => log.add('confirm $code');
}

class _Codes implements PasswordCodeService {
  int sent = 0;
  final confirmed = <String>[];
  @override
  Future<void> send() async => sent++;
  @override
  Future<void> confirm(String code) async => confirmed.add(code);
}

const _verified = AccountLimit(tier: KycTier.nin, limit: 5000000, used: 0, remaining: 5000000);
const _elig = StorefrontEligibility(eligible: false, ninVerified: true, completedCount: 0, trustScore: 50, lostDisputes: 0, missing: []);

List<Override> _profile({SecurityLock lock = SecurityLock.none, SecuritySettings settings = SecuritySettings.none, _Actions Function(Ref)? actions}) => [
      authUseCaseProvider.overrideWith(_Auth.new),
      connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
      guestModeProvider.overrideWith(_GuestOff.new),
      userProfileProvider.overrideWith(_Me.new),
      storefrontEligibilityProvider.overrideWith((ref) async => _elig),
      accountLimitProvider.overrideWith((ref) async => _verified),
      referralSummaryProvider.overrideWith((ref) async => const ReferralSummary(code: 'ADA1', earned: 0, pending: 0, referrals: [])),
      userPaymentLinksProvider.overrideWith(_Links.new),
      userPayoutDestinationsProvider.overrideWith(_Banks.new),
      securityLockProvider.overrideWith((ref) async => lock),
      securitySettingsProvider.overrideWith((ref) async => settings),
      if (actions != null) securitySettingsActionsProvider.overrideWith(actions),
    ];

Future<void> _openGroup(WidgetTester tester, String title) async {
  await tester.ensureVisible(find.text(title));
  await tester.tap(find.text(title));
  await settle(tester);
}

void main() {
  testWidgets('Profile → Security: Codes when abroad shows where codes go, and Change password when it last changed', (tester) async {
    await pumpScreen(tester, const ProfileScreen(), size: const Size(390, 2800), overrides: _profile(
      settings: SecuritySettings(abroadCodes: true, email: 'ada@example.com', emailVerified: true, passwordChangedAt: DateTime.now().subtract(const Duration(days: 95))),
    ));
    await _openGroup(tester, 'Security');
    expect(find.text('Codes when abroad'), findsOneWidget);
    expect(find.text('Sending codes to ada@example.com'), findsOneWidget);
    expect(tester.widget<Switch>(find.byKey(const ValueKey('profile-abroad-codes'))).value, isTrue);
    expect(find.text('Last changed 3 months ago'), findsOneWidget);
  });

  testWidgets('the on-hold banner shows only while the account is really locked', (tester) async {
    await pumpScreen(tester, const ProfileScreen(), size: const Size(390, 2800), overrides: _profile());
    expect(find.byKey(const ValueKey('account-on-hold')), findsNothing);
  });

  testWidgets('a locked account shows "Account on hold for your protection" on Profile', (tester) async {
    await pumpScreen(tester, const ProfileScreen(), size: const Size(390, 2800), overrides: _profile(lock: const SecurityLock(locked: true, deviceName: 'Tecno')));
    expect(find.byKey(const ValueKey('account-on-hold')), findsOneWidget);
    expect(find.text('Account on hold for your protection'), findsOneWidget);
  });

  testWidgets('the legal-name chip opens the name sheet, and "refresh my name" sends a real request once', (tester) async {
    late _Actions fake;
    await pumpScreen(tester, const ProfileScreen(), size: const Size(390, 2800), overrides: _profile(actions: (ref) => fake = _Actions(ref)));
    await tester.tap(find.byKey(const ValueKey('profile-legal-name')));
    await settle(tester);
    expect(find.byKey(const ValueKey('legal-name-sheet')), findsOneWidget);
    expect(find.text('ADA OKAFOR · from your ID'), findsOneWidget);
    await tester.tap(find.text('I’ve updated my NIN · refresh my name'));
    await settle(tester);
    expect(fake.refreshes, 1);
    expect(find.text('Request sent · we’ll re-check NIMC'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('legal-name-refresh')));
    await settle(tester);
    expect(fake.refreshes, 1, reason: 'asking again does not send a second request');
  });

  testWidgets('Notifications: money is always on; delivery, chat and offers have their own switches', (tester) async {
    await pumpScreen(tester, const ManageNotificationsScreen(), size: const Size(390, 1600), overrides: [
      notificationSettingsProvider.overrideWith((ref) async => const NotificationSettings({'push': true, 'email': false, 'sms': false}, {'push': true, 'email': false, 'sms': false},
          events: {'delivery': false, 'chat': true, 'offers': false})),
    ]);
    final money = tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-event-money')));
    expect(money.value, isTrue);
    expect(money.onChanged, isNull, reason: 'funds secured, released and refunded can’t be turned off');
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-event-delivery'))).value, isFalse);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-event-chat'))).value, isTrue);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('notification-event-offers'))).onChanged, isNotNull);
  });

  test('settings read the per-event switches, with offers off and the rest on by default', () {
    final s = NotificationSettings.fromJson({'preferences': {'push': true}, 'available': {'push': true}});
    expect(s.events, {'delivery': true, 'chat': true, 'offers': false});
    final t = NotificationSettings.fromJson({'preferences': {'push': true}, 'available': {'push': true}, 'events': {'delivery': false, 'offers': true}});
    expect(t.events, {'delivery': false, 'chat': true, 'offers': true});
  });

  testWidgets('Change password needs the texted code before it can be updated', (tester) async {
    final codes = _Codes();
    await pumpScreen(tester, const ChangePasswordScreen(), size: const Size(390, 1800), overrides: [
      ..._profile(settings: SecuritySettings(passwordChangedAt: DateTime.now().subtract(const Duration(days: 2)))),
      passwordCodeServiceProvider.overrideWithValue(codes),
    ]);
    expect(find.text('Last changed 2 days ago'), findsOneWidget);
    expect(find.textContaining('+234 803 ••• 7790'), findsOneWidget);
    expect(find.text('Require biometrics for releases'), findsOneWidget);
    expect(find.text('Sign out other devices'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'OldPass1');
    await tester.enterText(fields.at(1), 'NewPass12');
    await tester.enterText(fields.at(2), 'NewPass12');
    await settle(tester);
    bool enabled() => tester.widget<PrimaryButton>(find.byKey(const ValueKey('password-update'))).onPressed != null;
    expect(enabled(), isFalse, reason: 'no code yet');
    await tester.tap(find.byKey(const ValueKey('password-send-code')));
    await settle(tester);
    expect(codes.sent, 1);
    await tester.enterText(find.byKey(const ValueKey('password-code')), '123456');
    await settle(tester);
    expect(enabled(), isTrue);
  });

  testWidgets('Change phone number: the password is approved by the server before a code goes to the new number', (tester) async {
    final log = <String>[];
    await pumpScreen(tester, const ChangePhoneScreen(), size: const Size(390, 1400), overrides: [
      ..._profile(),
      securitySettingsActionsProvider.overrideWith((ref) => _PhoneActions(ref, log)),
      phoneChangeServiceProvider.overrideWithValue(_PhoneChange(log)),
      // What the server moved with the phone (contact-change.ts followPhoneChange): WhatsApp and the shop's order number.
      whatsAppStatusProvider.overrideWith((ref) async => {'linked': true, 'maskedNumber': '•••9999'}),
      myStorefrontProvider.overrideWith((ref) async => const Storefront(id: 's1', ownerId: 'u1', handle: 'ada', name: 'Ada', status: 'LIVE', whatsapp: '+2348039999999')),
    ]);
    bool sendEnabled() => tester.widget<OutlinedButton>(find.byKey(const ValueKey('change-phone-send'))).onPressed != null;
    bool submitEnabled() => tester.widget<PrimaryButton>(find.byKey(const ValueKey('change-phone-submit'))).onPressed != null;
    expect(sendEnabled(), isFalse);
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('change-phone-number')), matching: find.byType(TextField)), '8039999999');
    await settle(tester);
    expect(sendEnabled(), isFalse, reason: 'needs the password too');
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('change-phone-password')), matching: find.byType(TextField)), 'Secret123');
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('change-phone-send')));
    await settle(tester);
    expect(log, ['approve +2348039999999 Secret123', 'request +2348039999999']);
    expect(submitEnabled(), isFalse, reason: 'no code yet');
    await tester.enterText(find.byKey(const ValueKey('change-phone-code')), '123456');
    await settle(tester);
    expect(submitEnabled(), isTrue);
    // The "Code sent" note covers the button in a test window, so press it directly.
    tester.widget<PrimaryButton>(find.byKey(const ValueKey('change-phone-submit'))).onPressed!();
    await settle(tester);
    expect(log.last, 'confirm 123456');
    // Then a summary of what now uses the new number.
    expect(find.byKey(const Key('phone-moved-signin')), findsOneWidget);
    expect(find.text('Cleer on WhatsApp uses •••9999'), findsOneWidget);
    expect(find.text('Your shop’s order number is •••9999'), findsOneWidget);
    expect(find.byKey(const Key('phone-use-for-shop')), findsNothing);
  });

  testWidgets('Change phone number: a refused password sends no code, and the same number is caught', (tester) async {
    final log = <String>[];
    await pumpScreen(tester, const ChangePhoneScreen(), size: const Size(390, 1400), overrides: [
      ..._profile(),
      securitySettingsActionsProvider.overrideWith((ref) => _PhoneActions(ref, log, refuse: true)),
      phoneChangeServiceProvider.overrideWithValue(_PhoneChange(log)),
    ]);
    final number = find.descendant(of: find.byKey(const ValueKey('change-phone-number')), matching: find.byType(TextField));
    await tester.enterText(find.descendant(of: find.byKey(const ValueKey('change-phone-password')), matching: find.byType(TextField)), 'wrong');
    await tester.enterText(number, '8039999999');
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('change-phone-send')));
    await settle(tester);
    expect(log, isEmpty);
    expect(find.byKey(const ValueKey('change-phone-error')), findsOneWidget);
    await tester.enterText(number, '8034127790');
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('change-phone-send')));
    await settle(tester);
    expect(find.text("That's already your number."), findsOneWidget);
    expect(log, isEmpty);
  });

  testWidgets('Quick unlock offers "Not Ada? Switch account"', (tester) async {
    await pumpScreen(tester, const QuickUnlockScreen(), overrides: _profile());
    expect(find.text('Not Ada? Switch account'), findsOneWidget);
  });

  test('receipts: paid deals only, newest first, once each', () {
    Agreement deal(String id, AgreementStatus status, int day) => Agreement(id: id, shortCode: 'ABCD-$id', amount: 1000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
        category: AgreementCategory.physicalGoods, description: 'Item $id', initiatorRole: InitiatorRole.sender, status: status, createdAt: DateTime(2026, 12, day));
    final list = receiptDeals([
      deal('1', AgreementStatus.released, 1), deal('2', AgreementStatus.awaitingFunding, 2), deal('3', AgreementStatus.funded, 3),
      deal('3', AgreementStatus.funded, 3), deal('4', AgreementStatus.disputed, 4), deal('5', AgreementStatus.cancelled, 5),
    ]);
    expect(list.map((a) => a.id), ['4', '3', '1']);
  });

  test('popular bank chips match the bank list by name and skip banks it does not have', () {
    final banks = [const Bank(id: '1', code: '058', name: 'Guaranty Trust Bank'), const Bank(id: '2', code: '044', name: 'Access Bank'), const Bank(id: '3', code: '50515', name: 'Moniepoint MFB'), const Bank(id: '4', code: '214', name: 'First City Monument Bank')];
    expect(popularBanks(banks).map((p) => (p.$1, p.$2.code)), [('GTBank', '058'), ('Access', '044'), ('Moniepoint', '50515')]);
  });

  test('a link that was never a Cleer code reads "not found"; a real one that ended reads "no longer available"', () {
    final gone = StateError('This link is no longer available.');
    expect(linkBlockReasonFrom(gone, shortCode: 'K7P2-QX4M'), LinkBlockReason.unavailable);
    expect(linkBlockReasonFrom(gone, shortCode: 'R3LM8A'), LinkBlockReason.unavailable);
    expect(linkBlockReasonFrom(gone, shortCode: 'not a code!'), LinkBlockReason.notFound);
    expect(linkBlockReasonFrom(gone), LinkBlockReason.unavailable);
  });
}
