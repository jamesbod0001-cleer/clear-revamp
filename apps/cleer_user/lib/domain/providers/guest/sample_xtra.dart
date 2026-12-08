import 'package:cleer/domain/providers/trust/trust_history_provider.dart';
import 'package:cleer_core/models/v5/v5_models.dart';

/// Sample records for "Look around" (guest) mode on the abroad, rider, trust, agent and WhatsApp screens.
/// Nothing here is real.
abstract final class XtraSample {
  static final _now = DateTime.now();

  // ---------------- Abroad ----------------

  /// The sample deal shipped abroad, opened from "Buying from abroad" in preview.
  static const abroadDealId = 'xtra-abroad';
  static const abroadShortCode = '7KQ2M';
  static const abroadAmount = 540500.0;
  static const abroadSeller = 'Adaeze';
  static const abroadCountry = 'GB';

  /// Today's code in the sample "live proof photo" request.
  static const proofCode = '7KQ2';

  static Shipment abroadShipment() => Shipment(
        id: 'xtra-sh1',
        agreementId: abroadDealId,
        method: DeliveryMethod.courier,
        status: ShipmentStatus.inTransit,
        kind: DeliveryKind.ownWaybill,
        provider: 'DHL',
        waybillNumber: '4829173350',
        trackingUrl: 'https://www.dhl.com/global-en/home/tracking.html?tracking-id=4829173350',
        externalTracking: true,
        destinationCountry: abroadCountry,
        hasPackingVideo: true,
      );

  static final abroadEvents = <DeliveryEvent>[
    DeliveryEvent(id: 'x1', type: 'PACKING_PHOTO', source: 'SELLER_APP', occurredAt: _now.subtract(const Duration(days: 2, hours: 6)), lat: 6.6018, lng: 3.3515, hash: 'a91f3c77e0b2'),
    DeliveryEvent(id: 'x2', type: 'PACKING_VIDEO', source: 'SELLER_APP', occurredAt: _now.subtract(const Duration(days: 2, hours: 5, minutes: 50)), lat: 6.6018, lng: 3.3515, hash: 'c04de8812f9a'),
    DeliveryEvent(id: 'x3', type: 'WAYBILL', source: 'SELLER_APP', occurredAt: _now.subtract(const Duration(days: 2, hours: 2)), note: 'DHL Express 4829173350'),
    DeliveryEvent(id: 'x4', type: 'IN_TRANSIT', source: 'COURIER_API', occurredAt: _now.subtract(const Duration(days: 1, hours: 9)), note: 'Cleared export customs, Lagos'),
    DeliveryEvent(id: 'x5', type: 'IN_TRANSIT', source: 'COURIER_API', occurredAt: _now.subtract(const Duration(hours: 16)), note: 'In the air to London'),
  ];

  /// What a seller check shows for a registered seller (the server's lookupRecipient answer).
  static const sellerCheck = <String, dynamic>{
    'found': true,
    'name': 'Adaeze O.',
    'trustScore': 91,
    'completedCount': 31,
    'lostDisputes': 0,
    'memberSince': '2025-03-04',
    'verified': true,
    'business': true,
    'rating': 4.8,
    'ratings': 26,
  };

  // ---------------- Trust ----------------

  /// A score that dropped out of Excellent this week, for the Trust Score page in preview.
  static TrustHistory trustHistory() => TrustHistory(score: 74, rating: 4.7, ratings: 18, changes: [
        TrustChange(heading: 'Sent an item 2 days late · Logo design', points: -2, scoreAfter: 74, createdAt: _now.subtract(const Duration(days: 2))),
        TrustChange(heading: 'Lost a dispute · Sneakers', points: -6, scoreAfter: 76, createdAt: _now.subtract(const Duration(days: 4))),
        TrustChange(heading: 'Completed a deal on time · Sofa set deposit', points: 1, scoreAfter: 82, createdAt: _now.subtract(const Duration(days: 9))),
      ]);
}
