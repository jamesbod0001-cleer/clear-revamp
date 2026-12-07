import 'dart:async';

import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/accept_agreement_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/agreement/agreement_preview.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'signup_test.dart' show signedOutOverrides;

class _Vm extends AcceptAgreementViewModel {
  @override
  FutureOr<AcceptAgreementState> build(String shortCode) => AcceptAgreementState(
        agreementPreview: AgreementPreview(
          shortCode: shortCode, amount: 0, currency: 'NGN', disbursementType: DisbursementType.oneTime,
          category: AgreementCategory.physicalGoods, description: '', initiatorRole: InitiatorRole.sender,
          status: AgreementStatus.awaitingRecipient,
          initiator: const UserPreview(id: 'i', firstName: 'Olabode', lastName: 'A.'),
        ),
      );
}

class _NoUser extends UserProfile {
  @override
  FutureOr<User?> build() => null;
}

void main() {
  testWidgets('signed out locked preview', (tester) async {
    await pumpScreen(tester, const AcceptAgreementScreen(shortCode: 'ABC'), overrides: [
      ...signedOutOverrides,
      userProfileProvider.overrideWith(_NoUser.new),
      acceptAgreementViewModelProvider('ABC').overrideWith(_Vm.new),
    ]);
    await snap(tester, 'preview_out');
  });
}
