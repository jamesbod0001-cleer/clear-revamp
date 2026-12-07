import 'dart:async';

import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/payment/rider_escrow_confirmation_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'screenshots/harness.dart';

class _DoorPreview extends AcceptAgreementViewModel {
  _DoorPreview({this.isInvitee = true});

  final bool isInvitee;

  @override
  FutureOr<AcceptAgreementState> build(String shortCode) => AcceptAgreementState(
        agreementPreview: AgreementPreview(
          shortCode: shortCode,
          amount: isInvitee ? 48000 : 0,
          currency: 'NGN',
          disbursementType: DisbursementType.oneTime,
          category: AgreementCategory.physicalGoods,
          description: 'Ankara gown, size 12',
          initiatorRole: InitiatorRole.sender,
          status: AgreementStatus.inProgress,
          isInvitee: isInvitee,
        ),
      );
}

class _SignedOut extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
}

class _PublicDoorPreview extends _DoorPreview {
  _PublicDoorPreview() : super(isInvitee: false);
}

void main() {
  testWidgets('agreement participant can show escrow confirmation QR and amount', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const RiderEscrowConfirmationScreen(shortCode: 'P4D7-KQ01'),
      overrides: [
        acceptAgreementViewModelProvider(
          'P4D7-KQ01',
        ).overrideWith(_DoorPreview.new),
        riderPodEligibilityProvider('P4D7-KQ01').overrideWith(
          (ref) async => true,
        ),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Rider payment confirmation'), findsOneWidget);
    expect(find.textContaining('Ankara gown, size 12'), findsOneWidget);
    expect(find.text('Payment held'), findsOneWidget);
    expect(find.textContaining('48,000'), findsOneWidget);
    expect(find.textContaining('Pay '), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('public Rider verification does not reveal the amount or QR', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const RiderEscrowConfirmationScreen(shortCode: 'P4D7-KQ01'),
      overrides: [
        acceptAgreementViewModelProvider(
          'P4D7-KQ01',
        ).overrideWith(_PublicDoorPreview.new),
        riderPodEligibilityProvider('P4D7-KQ01').overrideWith(
          (ref) async => true,
        ),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.text('Payment held'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.textContaining('Ankara gown'), findsNothing);
  });

  testWidgets('inactive Rider link cannot open the escrow confirmation', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const RiderEscrowConfirmationScreen(shortCode: 'P4D7-KQ01'),
      overrides: [
        riderPodEligibilityProvider('P4D7-KQ01').overrideWith(
          (ref) async => false,
        ),
        // The page's way out depends on whether the visitor is signed in. A rider usually is not.
        authUseCaseProvider.overrideWith(_SignedOut.new),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Link no longer active'), findsOneWidget);
    expect(find.text('Verify a different link'), findsOneWidget);
    expect(find.text('Go to Cleer'), findsOneWidget);
    expect(find.text('Rider payment confirmation'), findsNothing);
  });
}
