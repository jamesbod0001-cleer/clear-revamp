import 'dart:async';

import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/accept_agreement_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

class _Preview extends AcceptAgreementViewModel {
  @override
  FutureOr<AcceptAgreementState> build(String shortCode) => const AcceptAgreementState(
        agreementPreview: AgreementPreview(
          shortCode: 'K7P2QX',
          amount: 0,
          currency: 'NGN',
          disbursementType: DisbursementType.oneTime,
          category: AgreementCategory.physicalGoods,
          description: '',
          initiatorRole: InitiatorRole.recipient,
          status: AgreementStatus.awaitingRecipient,
          initiator: UserPreview(id: 'u1', firstName: 'Tunde', lastName: 'B.'),
          amountRange: '₦1.1m–₦1.2m',
          lockedToMasked: '+234 803 ••• 1234',
          initiatorTrust: 92,
          initiatorCompleted: 34,
        ),
      );
}

class _Full extends AcceptAgreementViewModel {
  @override
  FutureOr<AcceptAgreementState> build(String shortCode) => AcceptAgreementState(
        agreementPreview: AgreementPreview(
          shortCode: 'K7P2QX',
          amount: 1150000,
          currency: 'NGN',
          disbursementType: DisbursementType.oneTime,
          category: AgreementCategory.physicalGoods,
          description: 'iPhone 15 Pro Max, 256GB',
          initiatorRole: InitiatorRole.sender,
          status: AgreementStatus.awaitingRecipient,
          initiator: const UserPreview(id: 'u1', firstName: 'Tunde', lastName: 'Bakare'),
          lockedToMasked: '+234 803 ••• 1234',
          isInvitee: true,
          fundsSecured: true,
          expectedReleaseDate: DateTime(2026, 11, 2),
        ),
      );
}

void main() {
  testWidgets('shared link full view renders', (tester) async {
    await pumpScreen(
      tester,
      const AcceptAgreementScreen(shortCode: 'K7P2QX', action: null),
      size: const Size(390, 844),
      overrides: [...guestOverrides, acceptAgreementViewModelProvider('K7P2QX').overrideWith(_Full.new)],
    );
    await tester.pump(const Duration(milliseconds: 500));
    await snap(tester, 'link_full');
    expect(tester.takeException(), isNull);
  });

  testWidgets('shared link preview renders', (tester) async {
    await pumpScreen(
      tester,
      const AcceptAgreementScreen(shortCode: 'K7P2QX', action: null),
      size: const Size(390, 844),
      overrides: [...guestOverrides, acceptAgreementViewModelProvider('K7P2QX').overrideWith(_Preview.new)],
    );
    await tester.pump(const Duration(milliseconds: 500));
    await snap(tester, 'link_preview');
    expect(tester.takeException(), isNull);
  });
}
