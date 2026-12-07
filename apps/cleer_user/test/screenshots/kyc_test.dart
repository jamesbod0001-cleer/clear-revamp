import 'dart:async';

import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/kyc/widgets/verify_identity_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null, isRegistrationComplete: false);
}

class _Profile extends UserProfile {
  @override
  FutureOr<User?> build() => const User(
      id: 'u1', identityId: 'i1', phoneNumber: '+2348035551234', firstName: 'Tunde', lastName: 'Bakare', flutterwaveCustomerId: 'c1');
}

final signedInOverrides = [
  authUseCaseProvider.overrideWith(_SignedIn.new),
  userProfileProvider.overrideWith(_Profile.new),
  connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
  accountLimitProvider.overrideWith((ref) async => const AccountLimit(tier: KycTier.phone, limit: 50000, used: 0, remaining: 50000)),
];

void main() {
  testWidgets('su3 enter NIN', (tester) async {
    await pumpScreen(tester, const VerifyIdentityScreen(signup: true), overrides: signedInOverrides);
    await snap(tester, 'su3_enter');
    await tester.enterText(find.byType(TextField).first, '12345678482');
    await tester.tap(find.textContaining('I agree'));
    await settle(tester);
    await snap(tester, 'su3_enter_ok');
    await tester.tap(find.text('Verify NIN'));
    await settle(tester);
    await snap(tester, 'su3_selfie');
  });

  testWidgets('su3 found', (tester) async {
    await pumpScreen(
        tester,
        const VerifyIdentityScreen(
            signup: true,
            initialResult: IdentityResult(status: IdentityStatus.verified, legalFirstName: 'Tunde Adewale', legalLastName: 'Bakare')),
        overrides: signedInOverrides);
    await snap(tester, 'su3_found');
    await tester.tap(find.text('This isn’t me'));
    await settle(tester);
    await snap(tester, 'su3_notme');
  });

  for (final (name, r) in [
    ('dup', const IdentityResult(status: IdentityStatus.failed, reason: 'NIN_IN_USE', attemptsLeft: 2)),
    ('nomatch', const IdentityResult(status: IdentityStatus.failed, reason: 'FACE_MISMATCH', attemptsLeft: 2)),
    ('review', const IdentityResult(status: IdentityStatus.manualReview, reason: 'NAME_MISMATCH')),
  ]) {
    testWidgets('su3 blocked $name', (tester) async {
      await pumpScreen(tester, VerifyIdentityScreen(signup: true, initialResult: r), overrides: signedInOverrides);
      await snap(tester, 'su3_$name');
    });
  }
}
