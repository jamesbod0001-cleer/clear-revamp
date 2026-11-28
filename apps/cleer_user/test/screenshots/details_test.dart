import 'dart:ui' show Size;
import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/agreement_details_screen.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

class _SignedOut extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
}

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

final guestOverrides = [
  authUseCaseProvider.overrideWith(_SignedOut.new),
  guestModeProvider.overrideWith(_GuestOn.new),
  connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
];

void main() {
  for (final id in ['a1', 'a3', 'a5']) {
    testWidgets('details $id', (tester) async {
      final a = SampleData.ongoingAgreements.firstWhere((x) => x.id == id);
      await pumpScreen(tester, AgreementDetailsScreen(agreementId: id, initialAgreement: a), size: const Size(390, 2200), overrides: guestOverrides);
      await tester.pump(const Duration(seconds: 1));
      await snap(tester, 'det_$id');
    });
  }
}
