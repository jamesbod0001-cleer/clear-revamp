import 'package:cleer/domain/policies/agreement_action_policy.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

Agreement order({
  AgreementStatus status = AgreementStatus.inProgress,
  AgreementCategory category = AgreementCategory.physicalGoods,
  PhysicalDeliveryContextStatus? delivery,
  bool shipmentBooked = false,
}) => Agreement(
  id: 'a1',
  shortCode: 'ABC123',
  amount: 5000,
  currency: 'NGN',
  disbursementType: DisbursementType.oneTime,
  category: category,
  description: 'Shop order',
  initiatorRole: InitiatorRole.sender,
  status: status,
  physicalDeliveryContext: delivery == null
      ? null
      : PhysicalDeliveryContext(status: delivery),
  senderId: 'buyer',
  recipientId: 'seller',
  shipmentBooked: shipmentBooked,
);

void main() {
  test('a paid shop order with no delivery steps is the seller\'s to ship', () {
    expect(paidAgreementSellerActs(order()), isTrue);
    expect(
      paidAgreementSellerActs(order(status: AgreementStatus.funded)),
      isTrue,
    );
  });

  test('once a delivery is booked the next step is the buyer\'s', () {
    expect(paidAgreementSellerActs(order(shipmentBooked: true)), isFalse);
  });

  test('app-tracked delivery steps keep their owner', () {
    expect(
      paidAgreementSellerActs(
        order(delivery: PhysicalDeliveryContextStatus.awaitingPackaging),
      ),
      isTrue,
    );
    expect(
      paidAgreementSellerActs(
        order(
          delivery: PhysicalDeliveryContextStatus.awaitingBuyerAcknowledgement,
        ),
      ),
      isFalse,
    );
    expect(
      paidAgreementSellerActs(
        order(delivery: PhysicalDeliveryContextStatus.inTransit),
      ),
      isNull,
    );
  });

  test('unpaid and closed agreements have no paid step', () {
    expect(
      paidAgreementSellerActs(order(status: AgreementStatus.awaitingFunding)),
      isNull,
    );
    expect(
      paidAgreementSellerActs(order(status: AgreementStatus.released)),
      isNull,
    );
  });

  test('a one-off service is the provider\'s to finish', () {
    expect(
      paidAgreementSellerActs(order(category: AgreementCategory.servicesWork)),
      isTrue,
    );
  });
}
