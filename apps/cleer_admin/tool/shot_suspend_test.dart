import 'package:cleer_admin/ui/pages/suspend_account_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'shot_harness.dart';

// The suspend dialog, opened from a plain button. Run with SHOT_TAP=Open. Invented sample data.
void main() {
  testWidgets('suspend account dialog', (tester) => shoot(tester, () => Consumer(builder: (context, ref, _) => Center(child: TextButton(
        onPressed: () => showSuspendAccountDialog(context, ref, userId: 'u-1001', name: 'Chidi O.', accountStatus: 'ACTIVE'),
        child: const Text('Open')))), (view, params) => null));
}
