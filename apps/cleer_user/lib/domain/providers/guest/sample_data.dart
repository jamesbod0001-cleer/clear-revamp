import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';

/// Sample records shown in "Look around" (guest) mode. Nothing here is real.
abstract final class SampleData {
  static const guestUser = User(
    id: 'guest',
    identityId: 'guest',
    phoneNumber: '+2340000000000',
    firstName: 'Guest',
    lastName: '',
    flutterwaveCustomerId: '',
  );

  static const chioma = User(
      id: 's1', identityId: 's1', phoneNumber: '+2348035551001', firstName: 'Chioma', lastName: 'Okafor', flutterwaveCustomerId: '');
  static const lumen = User(
      id: 's2', identityId: 's2', phoneNumber: '+2348035551002', firstName: 'Studio', lastName: 'Lumen', flutterwaveCustomerId: '');
  static const emeka = User(
      id: 's3', identityId: 's3', phoneNumber: '+2348035551003', firstName: 'Emeka', lastName: 'Obi', flutterwaveCustomerId: '');
  static const folake = User(
      id: 's4', identityId: 's4', phoneNumber: '+2348035551004', firstName: 'Folake', lastName: 'Adebayo', flutterwaveCustomerId: '');
  static const kemi = User(
      id: 's5', identityId: 's5', phoneNumber: '+2348035551005', firstName: 'Kemi', lastName: 'Adeyemi', flutterwaveCustomerId: '');
  static const bisi = User(
      id: 's6', identityId: 's6', phoneNumber: '+2348035551006', firstName: 'Bisi', lastName: 'Lawal', flutterwaveCustomerId: '');

  static final _today = DateTime.now();

  static final ongoingAgreements = <Agreement>[
    Agreement(
      id: 'a1', shortCode: 'K7P2QX', amount: 1150000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'iPhone 15 Pro Max, 256GB', initiatorRole: InitiatorRole.sender,
      status: AgreementStatus.readyForRelease, initiator: guestUser, sender: guestUser, recipient: chioma,
      physicalDeliveryContext: const PhysicalDeliveryContext(status: PhysicalDeliveryContextStatus.inTransit),
      releaseEligibleAt: _today.add(const Duration(hours: 8, minutes: 30)),
      participants: const ['guest', 's1'], createdAt: _today.subtract(const Duration(days: 6)),
      expectedReleaseDate: _today.add(const Duration(days: 1)),
    ),
    Agreement(
      id: 'a2', shortCode: 'R3LM8A', amount: 320000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.servicesWork, description: 'Brand identity kit: logo, type & colour', initiatorRole: InitiatorRole.recipient,
      status: AgreementStatus.awaitingFunding, initiator: lumen, sender: guestUser, recipient: lumen,
      participants: const ['guest', 's2'], createdAt: _today.subtract(const Duration(hours: 3)),
      expectedReleaseDate: _today.add(const Duration(days: 7)),
    ),
    Agreement(
      id: 'a3', shortCode: 'E0B4MS', amount: 340000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.servicesWork, description: 'Website & logo design', initiatorRole: InitiatorRole.sender,
      status: AgreementStatus.inProgress, initiator: guestUser, sender: guestUser, recipient: emeka,
      participants: const ['guest', 's3'], createdAt: _today.subtract(const Duration(days: 28)),
      expectedReleaseDate: _today.add(const Duration(days: 13)),
    ),
    Agreement(
      id: 'a4', shortCode: 'S0FA41', amount: 410000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: '3-seater sofa, grey velvet', initiatorRole: InitiatorRole.recipient,
      status: AgreementStatus.awaitingRecipient, initiator: guestUser, sender: folake, recipient: guestUser,
      participants: const ['guest', 's4'], createdAt: _today.subtract(const Duration(days: 2)),
    ),
    Agreement(
      id: 'a5', shortCode: 'KA62H5', amount: 62500, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'Hair care bundle (x12)', initiatorRole: InitiatorRole.sender,
      status: AgreementStatus.disputed, initiator: guestUser, sender: guestUser, recipient: kemi,
      participants: const ['guest', 's5'], createdAt: _today.subtract(const Duration(days: 7)),
    ),
    // The guest is the seller here and the buyer's money is held: Home shows it as coming to them, apart from
    // what they paid. In transit, so neither side has a step to take.
    Agreement(
      id: 'a8', shortCode: 'FN18BS', amount: 180000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'Standing fan, 18-inch (x4)', initiatorRole: InitiatorRole.recipient,
      status: AgreementStatus.inProgress, initiator: guestUser, sender: bisi, recipient: guestUser,
      physicalDeliveryContext: const PhysicalDeliveryContext(status: PhysicalDeliveryContextStatus.inTransit),
      participants: const ['guest', 's6'], createdAt: _today.subtract(const Duration(days: 1)),
      expectedReleaseDate: _today.add(const Duration(days: 2)),
    ),
  ];

  static final completedAgreements = <Agreement>[
    Agreement(
      id: 'a6', shortCode: 'ANK48F', amount: 48000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'Ankara fabric, 12 yards', initiatorRole: InitiatorRole.sender,
      status: AgreementStatus.released, initiator: guestUser, sender: guestUser, recipient: bisi,
      participants: const ['guest', 's6'], createdAt: _today.subtract(const Duration(days: 20)),
    ),
    Agreement(
      id: 'a7', shortCode: 'FIX25K', amount: 25000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.servicesWork, description: 'Laptop screen repair', initiatorRole: InitiatorRole.sender,
      status: AgreementStatus.cancelled, initiator: guestUser, sender: guestUser, recipient: emeka,
      participants: const ['guest', 's3'], createdAt: _today.subtract(const Duration(days: 22)),
    ),
  ];

  static final activities = <Activity>[
    Activity(
      id: 'ac1', userId: 'guest', type: ActivityType.delivery, heading: 'Package dispatched',
      supportingText: 'Chioma shared 3 package photos', formattedAmount: '₦1,150,000', description: 'iPhone 15 Pro Max',
      entityId: 'a1', createdAt: _today.subtract(const Duration(hours: 2)),
    ),
    Activity(
      id: 'ac2', userId: 'guest', type: ActivityType.payment, heading: 'Payment request',
      supportingText: 'Studio Lumen requested payment', formattedAmount: '₦320,000', description: 'Brand identity kit',
      entityId: 'a2', createdAt: _today.subtract(const Duration(hours: 3)),
    ),
    Activity(
      id: 'ac3', userId: 'guest', type: ActivityType.agreement, heading: 'Milestone released',
      supportingText: 'You released Milestone 2 to Emeka', formattedAmount: '₦85,000', description: 'Logo', isRead: true,
      entityId: 'a3', createdAt: _today.subtract(const Duration(days: 1, hours: 4)),
    ),
    Activity(
      id: 'ac4', userId: 'guest', type: ActivityType.dispute, heading: 'Issue under review',
      supportingText: 'Cleer is reviewing your report', description: 'Kemi Adeyemi', isRead: true,
      entityId: 'a5', createdAt: _today.subtract(const Duration(days: 1, hours: 9)),
    ),
  ];

  static List<StatusHistory> statusHistory(String agreementId) {
    final a = [...ongoingAgreements, ...completedAgreements].where((x) => x.id == agreementId).firstOrNull;
    if (a == null) return const [];
    final created = a.createdAt ?? _today;
    StatusHistory h(String from, String to, int hoursAfter, String by) => StatusHistory(
        entityId: agreementId, entityType: 'AGREEMENT', context: '', oldStatus: from, newStatus: to, changedBy: by,
        createdAt: created.add(Duration(hours: hoursAfter)));
    return switch (a.status) {
      AgreementStatus.readyForRelease => [h('DRAFT', 'AWAITING_RECIPIENT', 0, 'guest'), h('AWAITING_RECIPIENT', 'FUNDED', 2, 'guest'), h('FUNDED', 'IN_PROGRESS', 30, 's1'), h('IN_PROGRESS', 'READY_FOR_RELEASE', 120, 's1')],
      AgreementStatus.inProgress => [h('DRAFT', 'AWAITING_RECIPIENT', 0, 'guest'), h('AWAITING_RECIPIENT', 'FUNDED', 5, 'guest'), h('FUNDED', 'IN_PROGRESS', 24, 's3')],
      AgreementStatus.disputed => [h('DRAFT', 'AWAITING_RECIPIENT', 0, 'guest'), h('AWAITING_RECIPIENT', 'FUNDED', 1, 'guest'), h('FUNDED', 'IN_PROGRESS', 20, 's5'), h('IN_PROGRESS', 'DISPUTED', 90, 'guest')],
      AgreementStatus.released => [h('DRAFT', 'AWAITING_RECIPIENT', 0, 'guest'), h('AWAITING_RECIPIENT', 'FUNDED', 1, 'guest'), h('FUNDED', 'RELEASED', 140, 'guest')],
      AgreementStatus.cancelled => [h('DRAFT', 'AWAITING_RECIPIENT', 0, 'guest'), h('AWAITING_RECIPIENT', 'CANCELLED', 48, 'guest')],
      _ => [h('DRAFT', 'AWAITING_RECIPIENT', 0, 'guest')],
    };
  }

  /// Mirrors the cancel-options action for the sample agreements.
  static Map<String, dynamic> cancelOptions(String agreementId) {
    final iso = (DateTime d) => d.toUtc().toIso8601String();
    return switch (agreementId) {
      'a2' => {
          'status': 'AWAITING_FUNDING', 'isBuyer': true, 'paid': 0, 'acceptedAt': iso(_today.subtract(const Duration(hours: 3))),
          'payBy': iso(_today.add(const Duration(hours: 45))), 'canCancelNow': true, 'cancelNowReason': 'UNPAID',
        },
      'a4' => {
          'status': 'AWAITING_RECIPIENT', 'isBuyer': false, 'paid': 0, 'acceptBy': iso(_today.add(const Duration(days: 5))),
          'canCancelNow': true, 'cancelNowReason': 'UNPAID',
        },
      'a1' => {'status': 'READY_FOR_RELEASE', 'isBuyer': true, 'paid': 1150000, 'shipped': true, 'mustDispute': true},
      'a3' => {
          'status': 'IN_PROGRESS', 'isBuyer': true, 'paid': 340000, 'canRequest': true,
          'refundPreview': {'mutual': {'refund': 333200, 'feeKept': 6800, 'recoverFromSeller': 0, 'feeToBuyer': false}},
        },
      _ => {'status': 'DISPUTED', 'isBuyer': true, 'paid': 62500, 'shipped': true, 'mustDispute': true},
    };
  }

  static Shipment shipment(String agreementId) => Shipment(
      id: 'sh1', agreementId: agreementId, method: DeliveryMethod.courier, status: ShipmentStatus.inTransit,
      // A courier booked through Cleer, so the preview shows live courier tracking and no handover code.
      kind: DeliveryKind.courierBooked, provider: 'GIG Logistics', waybillNumber: 'GIG-88213451', eta: _today.add(const Duration(days: 1)));
  /// What a buyer could do on the sample delivery: the preview draws its buttons from this, like the real screen.
  static const shipmentBuyerActions = {'buyerConfirm', 'notArrived', 'reportIssue'};

  static final deliveryEvents = <DeliveryEvent>[
    DeliveryEvent(id: 'e1', type: 'PACKING_PHOTO', source: 'SELLER', occurredAt: _today.subtract(const Duration(days: 1, hours: 4)), note: 'Photo of sealed box with order code'),
    DeliveryEvent(id: 'e2', type: 'PICKED_UP', source: 'COURIER_API', occurredAt: _today.subtract(const Duration(days: 1, hours: 2)), note: 'Waybill GIG-88213451 scanned at Ikeja'),
    DeliveryEvent(id: 'e3', type: 'BOOKED', source: 'COURIER_API', occurredAt: _today.subtract(const Duration(hours: 3)), note: 'Arrived at GIG Lekki hub'),
  ];

  static const eligibility = StorefrontEligibility(
      eligible: true, ninVerified: true, completedCount: 34, trustScore: 92, lostDisputes: 0, missing: []);
  /// The preview's payout bank, shown on Profile as "SAMPLE ACCOUNT · preview" with a Sample tag, as in the prototype.
  static const payoutBank = PayoutDestination(
    accountNumber: '0000004821',
    bankCode: '058',
    bankName: 'GTBank',
    accountName: 'Sample account',
  );

  static const accountLimit = AccountLimit(tier: KycTier.nin, limit: 1000000, used: 0, remaining: 1000000);
}
