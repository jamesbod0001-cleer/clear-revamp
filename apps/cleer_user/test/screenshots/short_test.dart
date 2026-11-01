import 'dart:async';

import 'package:cleer/ui/auth/create_password/view_model/create_password_view_model.dart';
import 'package:cleer/ui/auth/create_password/widgets/create_password_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'signup_test.dart' show signedOutOverrides;

class _PwVm extends CreatePasswordViewModel {
  @override
  FutureOr<void> build() {}
}

void main() {
  testWidgets('su4 short viewport', (tester) async {
    await pumpScreen(tester, const CreatePasswordScreen(phoneNumber: '+2348035551234'),
        overrides: [...signedOutOverrides, createPasswordViewModelProvider.overrideWith(_PwVm.new)], size: const Size(390, 560));
    await tester.enterText(find.byType(TextField).first, 'Cleer2026');
    await settle(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await settle(tester);
    final btn = find.text('Create account');
    debugPrint('button visible: ${btn.evaluate().isNotEmpty}');
    await snap(tester, 'su4_short');
  });
}
