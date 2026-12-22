// The app's copy of the money and time rules must equal the server's (amplify/functions/shared/rules.ts). The server
// writes its figures to fixtures/rules_mirror.json (amplify/tests/rules-mirror.test.ts); this checks the app against it.
import 'dart:convert';
import 'dart:io';

import 'package:cleer_core/config/cleer_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fx = jsonDecode(File('test/fixtures/rules_mirror.json').readAsStringSync()) as Map<String, dynamic>;

  test('naira limits and bank charges match the server', () {
    final app = <String, num>{
      'limitPhone': CleerRules.limitPhone,
      'limitId': CleerRules.limitId,
      'limitBoth': CleerRules.limitBoth,
      'limitBusiness': CleerRules.limitBusiness,
      'mutualCancelReviewAbove': CleerRules.mutualCancelReviewAbove,
      'minDealAmount': CleerRules.minDealAmount,
      'payoutSendCostSmallUpTo': CleerRules.payoutSendCostSmallUpTo,
      'payoutSendCostSmall': CleerRules.payoutSendCostSmall,
      'payoutSendCostMediumUpTo': CleerRules.payoutSendCostMediumUpTo,
      'payoutSendCostMedium': CleerRules.payoutSendCostMedium,
      'payoutSendCostLarge': CleerRules.payoutSendCostLarge,
      'newSellerOrderCap': CleerRules.newSellerOrderCap,
    };
    final server = (fx['naira'] as Map<String, dynamic>).cast<String, num>();
    expect(app.keys.toSet(), server.keys.toSet());
    for (final e in server.entries) {
      expect(app[e.key], closeTo(e.value, 1e-9), reason: e.key);
    }
  });

  test('fee and cashback rates match the server', () {
    final app = <String, num>{
      'gatewayFeeRate': CleerRules.gatewayFeeRate,
      'feeFlat': CleerRules.feeFlat,
      'feeMin': CleerRules.feeMin,
      'feeCap': CleerRules.feeCap,
      'internationalCardRate': CleerRules.internationalCardRate,
      'cleerServiceFeeRate': CleerRules.cleerServiceFeeRate,
      'silverCashbackRate': CleerRules.silverCashbackRate,
      'goldCashbackRate': CleerRules.goldCashbackRate,
      'payoutNameMatchMin': CleerRules.payoutNameMatchMin,
    };
    final server = (fx['rates'] as Map<String, dynamic>).cast<String, num>();
    expect(app.keys.toSet(), server.keys.toSet());
    for (final e in server.entries) {
      expect(app[e.key], closeTo(e.value, 1e-9), reason: e.key);
    }
  });

  test('every waiting time matches the server, to the minute', () {
    final app = <String, num>{
      'inspectionStandard': CleerRules.inspectionStandard.inMinutes,
      'inspectionPerishable': CleerRules.inspectionPerishable.inMinutes,
      'inspectionGold': CleerRules.inspectionGold.inMinutes,
      'milestoneSilence': CleerRules.milestoneSilence.inMinutes,
      'internationalInspection': CleerRules.internationalInspection.inMinutes,
      'disputeResponse': CleerRules.disputeResponse.inMinutes,
      'disputeDecision': CleerRules.disputeDecision.inMinutes,
      'newPayoutBankHold': CleerRules.newPayoutBankHold.inMinutes,
      'changedPayoutBankHold': CleerRules.changedPayoutBankHold.inMinutes,
      'sellerAcceptWindow': CleerRules.sellerAcceptWindow.inMinutes,
      'payAfterAcceptWindow': CleerRules.payAfterAcceptWindow.inMinutes,
      'cancelRequestReply': CleerRules.cancelRequestReply.inMinutes,
      'deliveryGrace': CleerRules.deliveryGrace.inMinutes,
      'openLinkAcceptWindow': CleerRules.openLinkAcceptWindow.inMinutes,
      'bankDealAcceptWindow': CleerRules.bankDealAcceptWindow.inMinutes,
      'priceProposalAnswer': CleerRules.priceProposalAnswer.inMinutes,
      'releaseCoolOff': CleerRules.releaseCoolOff.inMinutes,
      'releaseReportCutoff': CleerRules.releaseReportCutoff.inMinutes,
      'extraCheckTime': CleerRules.extraCheckTime.inMinutes,
      'passwordResetReleaseWait': CleerRules.passwordResetReleaseWait.inMinutes,
      'underpaidTopUp': CleerRules.underpaidTopUp.inMinutes,
      'debitWatch': CleerRules.debitWatch.inMinutes,
      'reversalRepay': CleerRules.reversalRepay.inMinutes,
      'courierQuoteHold': CleerRules.courierQuoteHold.inMinutes,
      'bookingNoShowWait': CleerRules.bookingNoShowWait.inMinutes,
      'serviceCodeLock': CleerRules.serviceCodeLock.inMinutes,
      'serviceCodeValid': CleerRules.serviceCodeValid.inMinutes,
    };
    final server = (fx['minutes'] as Map<String, dynamic>).cast<String, num>();
    expect(app.keys.toSet(), server.keys.toSet());
    for (final e in server.entries) {
      expect(app[e.key], closeTo(e.value, 1e-9), reason: e.key);
    }
  });

  test('day counts and other whole numbers match the server', () {
    final app = <String, num>{
      'defaultDeliveryDays': CleerRules.defaultDeliveryDays,
      'internationalDeliveryDays': CleerRules.internationalDeliveryDays,
      'overpaidRefundWorkingDays': CleerRules.overpaidRefundWorkingDays,
      'ussdSessionSeconds': CleerRules.ussdSessionSeconds,
      'riderLinkDays': CleerRules.riderLinkDays,
      'riderNearMinutes': CleerRules.riderNearMinutes,
      'riderCitySpeedKmh': CleerRules.riderCitySpeedKmh,
      'courierFindHours': CleerRules.courierFindHours,
      'quietFromHour': CleerRules.quietFromHour,
      'quietToHour': CleerRules.quietToHour,
      'suggestionsPerDay': CleerRules.suggestionsPerDay,
      'lowStockAt': CleerRules.lowStockAt,
      'buyAgainCandidates': CleerRules.buyAgainCandidates,
      'buyAgainShown': CleerRules.buyAgainShown,
      'payAgainShown': CleerRules.payAgainShown,
      'bookingNoShowPercent': CleerRules.bookingNoShowPercent,
      'serviceCodeAttempts': CleerRules.serviceCodeAttempts,
    };
    final server = (fx['counts'] as Map<String, dynamic>).cast<String, num>();
    expect(app.keys.toSet(), server.keys.toSet());
    for (final e in server.entries) {
      expect(app[e.key], closeTo(e.value, 1e-9), reason: e.key);
    }
  });
}
