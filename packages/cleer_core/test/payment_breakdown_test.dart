import 'dart:convert';
import 'dart:io';

import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:test/test.dart';

void main() {
  test('matches the server fee for every amount, payer and waiver', () {
    final vectors = jsonDecode(File('test/fixtures/payment_breakdown_vectors.json').readAsStringSync()) as List;
    expect(vectors.length, greaterThan(50));
    for (final v in vectors.cast<Map<String, dynamic>>()) {
      final b = PaymentBreakdown.ofTotal(
        total: (v['total'] as num).toDouble(),
        feeBearer: v['feeBearer'] as String?,
        feeWaived: v['feeWaived'] as bool,
      );
      expect(b.buyerFee, (v['buyerFee'] as num).toDouble(), reason: '$v');
      expect(b.sellerFee, (v['sellerFee'] as num).toDouble(), reason: '$v');
      // "You receive" is the transfer the server sends: less the bank transfer charge.
      expect(b.sendCost, (v['sendCost'] as num).toDouble(), reason: '$v');
      expect(b.sellerReceives, (v['sellerReceives'] as num).toDouble(), reason: '$v');
    }
  });

  test('the bank transfer charge follows the tiers of the amount actually sent', () {
    expect(CleerRules.payoutSendCost(0), 0);
    expect(CleerRules.payoutSendCost(-5), 0);
    expect(CleerRules.payoutSendCost(1000), 10);
    expect(CleerRules.payoutSendCost(5000), 10);
    expect(CleerRules.payoutSendCost(5010), 10); // sent as ₦5,000
    expect(CleerRules.payoutSendCost(5010.01), 25);
    expect(CleerRules.payoutSendCost(50000), 25);
    expect(CleerRules.payoutSendCost(50025), 25); // sent as ₦50,000
    expect(CleerRules.payoutSendCost(50025.01), 50);
    expect(CleerRules.payoutSendCost(1000000), 50);
  });

  test('what the seller receives is the transfer: the item less their fee share and the bank transfer charge', () {
    final b = PaymentBreakdown.of(item: 10000, feeBearer: 'RECIPIENT');
    expect(b.sellerBeforeSendCost, 9600); // the fee on ₦10,000 is 2.5% + ₦150 = ₦400
    expect(b.sendCost, 25);
    expect(b.sellerReceives, 9575);
    // The buyer's side is untouched by the seller's bank transfer charge.
    expect(PaymentBreakdown.of(item: 10000).buyerTotal, 10400);
    // A payout that does not cover the charge shows as nothing, never below zero.
    expect(PaymentBreakdown.of(item: 8).sellerReceives, 0);
  });

  test('delivery is part of what is held and charged the fee, but is not paid to the seller', () {
    final b = PaymentBreakdown.ofTotal(total: 12500, deliveryFee: 2500, feeBearer: 'SPLIT');
    expect(b.item, 10000);
    expect(b.delivery, 2500);
    expect(b.escrow, 12500);
    expect(b.fee, 462.5); // 2.5% of item plus delivery, plus ₦150
    expect(b.buyerFee, 231.25);
    expect(b.buyerTotal, 12731.25);
    expect(b.sellerBeforeSendCost, 9768.75); // item less the seller's half of the fee; delivery goes to the courier
    expect(b.sellerReceives, 9743.75); // less the ₦25 bank transfer charge
  });

  test('money in equals money out, with nothing left for Cleer to cover', () {
    for (final bearer in ['SENDER', 'SPLIT', 'RECIPIENT']) {
      final b = PaymentBreakdown.of(item: 33333.33, delivery: 1750.5, feeBearer: bearer);
      // Buyer's payment = seller's payout + the bank's charge for sending it + courier + the processor's fee.
      expect((b.buyerTotal * 100).round(), ((b.sellerReceives + b.sendCost + b.delivery + b.fee) * 100).round(), reason: bearer);
    }
  });

  test('a waived fee costs neither side, and a bad delivery figure is ignored', () {
    final waived = PaymentBreakdown.of(item: 5000, delivery: 1000, feeWaived: true);
    expect([waived.buyerFee, waived.sellerFee, waived.buyerTotal], [0, 0, 6000]);
    final bad = PaymentBreakdown.ofTotal(total: 5000, deliveryFee: 9000);
    expect([bad.item, bad.delivery], [5000, 0]);
  });
}
