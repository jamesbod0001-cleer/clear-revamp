import 'package:cleer/domain/policies/payment_issue.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer_core/cleer_core.dart';

/// Preview ("Look around") records for the buyer journey: payment problems on the sample deals. Nothing here is real.
abstract final class SampleBuy {
  static final _now = DateTime.now();

  static const adaeze = User(
      id: 's7', identityId: 's7', phoneNumber: '+2348035551007', firstName: 'Adaeze', lastName: 'Okafor', flutterwaveCustomerId: '');

  /// The design's example deal (#7KQ2M), used by the buyer-journey tests. Not listed in the preview's deals, so
  /// Home's counts stay as they are; the problems below sit on the existing sample deals.
  static final underpaidDeal = Agreement(
    id: 'b1', shortCode: '7KQ2M', amount: 450000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
    category: AgreementCategory.physicalGoods, description: 'iPhone 13, 128 GB, Midnight', initiatorRole: InitiatorRole.sender,
    status: AgreementStatus.awaitingFunding, initiator: SampleData.guestUser, sender: SampleData.guestUser, recipient: adaeze,
    participants: const ['guest', 's7'], createdAt: _now.subtract(const Duration(hours: 5)),
  );

  /// One problem of each kind, spread over the sample deals so each screen can be opened in the preview.
  static PaymentIssue? paymentIssue(String agreementId) => switch (agreementId) {
        // The guest is the buyer of the brand kit and sent ₦6,400 short of the ₦326,400 total. The preview shows the
        // top-up the design describes.
        'a2' => PaymentIssue(
            kind: PaymentIssueKind.underpaid, state: PaymentIssueState.open, isBuyer: true, received: 320000, needed: 326400,
            difference: 6400, at: _now.subtract(const Duration(hours: 2)), deadline: _now.add(const Duration(hours: 46)), topUpOpen: true),
        'b1' => PaymentIssue(
            kind: PaymentIssueKind.underpaid, state: PaymentIssueState.open, isBuyer: true, received: 450000, needed: 459000,
            difference: 9000, at: _now.subtract(const Duration(hours: 2)), deadline: _now.add(const Duration(hours: 46)), topUpOpen: true),
        // The guest is the buyer and the transfer came from a family member's account.
        'a3' => PaymentIssue(
            kind: PaymentIssueKind.nameCheck, state: PaymentIssueState.open, isBuyer: true, received: 340000, needed: 340000,
            difference: 0, at: _now.subtract(const Duration(hours: 30)), payerName: 'CHIOMA ADEYEMI'),
        // The guest is the seller and the buyer's bank pulled the card payment back.
        'a8' => PaymentIssue(
            kind: PaymentIssueKind.reversed, state: PaymentIssueState.open, isBuyer: false, received: 180000, needed: 180000,
            difference: 180000, at: _now.subtract(const Duration(hours: 1)), deadline: _now.add(const Duration(hours: 23))),
        // The guest is the buyer and paid ₦2,000 too much; it is on its way back.
        'a6' => PaymentIssue(
            kind: PaymentIssueKind.overpaid, state: PaymentIssueState.refunding, isBuyer: true, received: 50000, needed: 48000,
            difference: 2000, at: _now.subtract(const Duration(days: 20))),
        _ => null,
      };

  /// The brand-kit deal (a6) was released when the guest's check time ended, 40 minutes ago.
  static DateTime? autoReleasedAt(String agreementId) => agreementId == 'a6' ? _now.subtract(const Duration(minutes: 40)) : null;

  /// Disputes on the sample deals: on a5 the seller agreed to refund, so the guest sends the hair bundle back first; and a split decision on a6 (60% of the item price to the
  /// seller, the rest back to the guest).
  static DisputeCase? dispute(String agreementId) => switch (agreementId) {
        'a5' => DisputeCase(
            id: 'd5', agreementId: 'a5', reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', raisedById: 'guest',
            respondentId: 's5', description: 'The colour is different from the photos.', awaitingReturn: true),
        'a6' => DisputeCase(
            id: 'd6', agreementId: 'a6', reason: 'not_as_described', status: 'RESOLVED', stage: 'DECIDED', raisedById: 'guest',
            respondentId: 's6', description: 'Two of the items were missing.', decision: 'SPLIT', splitPercentToSeller: 60,
            decidedAt: _now.subtract(const Duration(days: 19))),
        _ => null,
      };

  /// On the phone deal (a1) the courier stopped scanning the parcel two days ago.
  static DateTime? courierQuietAt(String agreementId) => agreementId == 'a1' ? _now.subtract(const Duration(days: 2, hours: 3)) : null;
}
