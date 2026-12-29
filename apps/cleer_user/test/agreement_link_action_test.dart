import 'package:cleer/ui/agreements/agreement_details/widgets/agreement_details_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

Agreement deal(AgreementStatus status, {AgreementCategory category = AgreementCategory.physicalGoods}) => Agreement(
      id: 'a1', shortCode: 'ABCD-1234', amount: 1000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: category, description: 'Phone', initiatorRole: InitiatorRole.sender, status: status,
      participants: const ['buyer', 'seller'], senderId: 'buyer', recipientId: 'seller');

void main() {
  test('a WhatsApp link opens pay or release only for the buyer at the right stage', () {
    expect(linkStep(deal(AgreementStatus.awaitingFunding), 'buyer', 'pay', null), 'pay');
    expect(linkStep(deal(AgreementStatus.awaitingFunding), 'seller', 'pay', null), isNull);
    // Pay on delivery by QR: a pay link on a paid deal says "Already paid" instead of opening a payment.
    expect(linkStep(deal(AgreementStatus.inProgress), 'buyer', 'pay', null), 'alreadyPaid');
    expect(linkStep(deal(AgreementStatus.funded), 'buyer', 'pay', null), 'alreadyPaid');
    expect(linkStep(deal(AgreementStatus.released), 'buyer', 'pay', null), 'alreadyPaid');
    expect(linkStep(deal(AgreementStatus.inProgress), 'seller', 'pay', null), isNull);
    expect(linkStep(deal(AgreementStatus.cancelled), 'buyer', 'pay', null), isNull);
    expect(linkStep(deal(AgreementStatus.readyForRelease), 'buyer', 'release', null), 'release');
    expect(linkStep(deal(AgreementStatus.readyForRelease), 'seller', 'release', null), isNull);
    expect(linkStep(deal(AgreementStatus.inProgress), 'buyer', 'release', null), isNull);
  });

  test('receipt and delivery tab open only when they exist; strangers get nothing', () {
    expect(linkStep(deal(AgreementStatus.released), 'seller', 'receipt', null), 'receipt');
    // The seller's "You've been paid" WhatsApp alert (Get receipt) goes out while the payout is still processing.
    expect(linkStep(deal(AgreementStatus.processingRelease), 'seller', 'receipt', null), 'receipt');
    expect(linkStep(deal(AgreementStatus.awaitingFunding), 'buyer', 'receipt', null), isNull);
    expect(linkStep(deal(AgreementStatus.inProgress), 'seller', null, 'delivery'), 'delivery');
    expect(linkStep(deal(AgreementStatus.inProgress, category: AgreementCategory.servicesWork), 'buyer', null, 'delivery'), isNull);
    expect(linkStep(deal(AgreementStatus.awaitingFunding), 'someone-else', 'pay', null), isNull);
    expect(linkStep(deal(AgreementStatus.awaitingFunding), null, 'pay', null), isNull);
  });
}
