import 'dart:async';

import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/create_password/view_model/create_password_view_model.dart';
import 'package:cleer/ui/auth/create_password/widgets/create_password_screen.dart';
import 'package:cleer/ui/auth/verify_phone_number/view_model/verify_phone_number_view_model.dart';
import 'package:cleer/ui/auth/verify_phone_number/widgets/verify_phone_number_screen.dart';
import 'package:cleer/ui/auth/verify_phone_number/models/verification_details.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

class _SignedOut extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
}

class _OtpVm extends VerifyPhoneNumberViewModel {
  @override
  FutureOr<SignUpDomainResult?> build() => null;
}

class _PwVm extends CreatePasswordViewModel {
  @override
  FutureOr<void> build() {}
}

final signedOutOverrides = [
  authUseCaseProvider.overrideWith(_SignedOut.new),
  connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
  biometricEnabledProvider.overrideWith((ref) async => true),
];

void main() {
  testWidgets('su2 enter the code', (tester) async {
    await pumpScreen(tester, const VerifyPhoneNumberScreen(
      details: VerificationDetails(username: '+2348035551234', destination: '+234 803 555 1234', deliveryMedium: 'SMS'),
    ), overrides: [...signedOutOverrides, verifyPhoneNumberViewModelProvider.overrideWith(_OtpVm.new)]);
    await snap(tester, 'su2');
  });

  testWidgets('su4 create a password', (tester) async {
    await pumpScreen(tester, const CreatePasswordScreen(phoneNumber: '+2348035551234'),
        overrides: [...signedOutOverrides, createPasswordViewModelProvider.overrideWith(_PwVm.new)]);
    await snap(tester, 'su4');
    await tester.enterText(find.byType(TextField).first, 'Cleer2026');
    await settle(tester);
    await snap(tester, 'su4b');
  });
}
