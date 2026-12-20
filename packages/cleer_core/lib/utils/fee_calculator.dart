import '../config/cleer_rules.dart';

/// Utility class for calculating transaction and platform fees.
abstract class FeeCalculator {
  /// The percentage part of the Cleer fee. The whole fee is [CleerRules.feeFor].
  static const double flutterwaveFeeRate = CleerRules.gatewayFeeRate;

  /// Cleer platform service fee rate (0% for now, configurable for future charges).
  static const double cleerFeeRate = 0.0;

  /// Calculates the Cleer platform fee based on the base agreement amount.
  static double calculateCleerFee(double agreementAmount) {
    if (agreementAmount <= 0) return 0.0;
    return agreementAmount * cleerFeeRate;
  }

  /// Calculates the requested charge base sent to Flutterwave (Agreement Amount + Cleer Fee).
  static double calculateChargeAmount(double agreementAmount) {
    if (agreementAmount <= 0) return 0.0;
    return agreementAmount + calculateCleerFee(agreementAmount);
  }

  /// The Cleer fee on [chargeAmount]: a rate plus a flat part, with a floor and a cap.
  static double calculateGatewayFee(double chargeAmount) {
    if (chargeAmount <= 0) return 0.0;
    return CleerRules.feeFor(chargeAmount);
  }

  /// Calculates the total combined fee (Cleer Fee + Gateway Fee).
  static double calculateTotalFee(double agreementAmount) {
    if (agreementAmount <= 0) return 0.0;
    final cleerFee = calculateCleerFee(agreementAmount);
    final chargeAmount = agreementAmount + cleerFee;
    return cleerFee + calculateGatewayFee(chargeAmount);
  }
}

/// Every naira of one deal, worked out once so each screen shows the same figures.
///
/// Mirrors the server (`feeShares` in amplify/functions/shared/level-perks.ts and `gatewayFeeFor` in
/// shared/rules.ts), including its rounding to the kobo. The payment fee is charged on the item and the
/// delivery together. Checked against the server's figures in test/payment_breakdown_test.dart.
class PaymentBreakdown {
  const PaymentBreakdown._({
    required this.item,
    required this.delivery,
    required this.buyerFee,
    required this.sellerFee,
    required this.feeWaived,
    this.feeBearerCode,
  });

  /// [item] is the price of the goods or service. [delivery] is the courier fee paid with it, if any.
  /// [feeBearer] is the server's value: SENDER (buyer), SPLIT or RECIPIENT (seller); anything else means buyer.
  factory PaymentBreakdown.of({required double item, double delivery = 0, String? feeBearer, bool feeWaived = false}) {
    final safeItem = item > 0 ? item : 0.0, safeDelivery = delivery > 0 ? delivery : 0.0;
    if (feeWaived) {
      return PaymentBreakdown._(item: safeItem, delivery: safeDelivery, buyerFee: 0, sellerFee: 0, feeWaived: true, feeBearerCode: feeBearer);
    }
    final fee = CleerRules.feeFor(safeItem + safeDelivery);
    final (buyer, seller) = switch (feeBearer) {
      'RECIPIENT' => (0.0, fee),
      'SPLIT' => (_kobo(fee / 2), _kobo(fee - _kobo(fee / 2))),
      _ => (fee, 0.0),
    };
    return PaymentBreakdown._(item: safeItem, delivery: safeDelivery, buyerFee: buyer, sellerFee: seller, feeWaived: false, feeBearerCode: feeBearer);
  }

  /// For a deal whose stored amount already includes delivery: [total] is item plus delivery.
  factory PaymentBreakdown.ofTotal({required double total, double? deliveryFee, String? feeBearer, bool feeWaived = false}) {
    final delivery = (deliveryFee ?? 0) > 0 && deliveryFee! < total ? deliveryFee : 0.0;
    return PaymentBreakdown.of(item: _kobo(total - delivery), delivery: delivery, feeBearer: feeBearer, feeWaived: feeWaived);
  }

  final double item, delivery, buyerFee, sellerFee;
  final bool feeWaived;

  /// The server's fee-bearer value this was worked out with, so the same deal can be priced again with delivery.
  final String? feeBearerCode;

  /// What is held in escrow: item plus delivery.
  double get escrow => _kobo(item + delivery);

  /// The whole payment fee, whoever pays it.
  double get fee => _kobo(buyerFee + sellerFee);

  /// What the buyer pays in all.
  double get buyerTotal => _kobo(escrow + buyerFee);

  /// The seller's money before the bank transfer charge: the item less their share of the fee.
  double get sellerBeforeSendCost => _kobo(item - sellerFee);

  /// The bank transfer charge taken from the payout (`payoutSendCost` in shared/rules.ts). The seller pays it.
  double get sendCost => CleerRules.payoutSendCost(sellerBeforeSendCost);

  /// What reaches the seller's bank account on release: the item less their share of the fee and the bank
  /// transfer charge. Delivery goes to the courier. Never below zero.
  double get sellerReceives {
    final net = _kobo(sellerBeforeSendCost - sendCost);
    return net > 0 ? net : 0;
  }

  static double _kobo(double v) => (v * 100).round() / 100;
}
