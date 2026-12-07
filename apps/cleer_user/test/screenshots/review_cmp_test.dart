import 'dart:async';

import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/agreement_review_step.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

class _Filled extends CreateAgreementViewModel {
  @override
  FutureOr<CreateAgreementState> build(AgreementType type) {
    final base = super.build(type) as CreateAgreementState;
    return base.copyWith(
      formData: base.formData.copyWith(
        amount: '250000',
        invitedPhone: '+2348031234567',
        category: AgreementCategory.physicalGoods,
        disbursementType: DisbursementType.oneTime,
        releaseDate: DateTime(2026, 11, 2),
        description: 'iPhone 15 Pro Max, 256GB',
      ),
    );
  }
}

void main() {
  testWidgets('send funds review renders', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: SafeArea(child: AgreementReviewStep(type: AgreementType.send))),
      size: const Size(390, 1300),
      overrides: [...guestOverrides, createAgreementViewModelProvider(AgreementType.send).overrideWith(_Filled.new)],
    );
    await tester.pump(const Duration(milliseconds: 500));
    await snap(tester, 'review_send');
    expect(tester.takeException(), isNull);
  });
}
