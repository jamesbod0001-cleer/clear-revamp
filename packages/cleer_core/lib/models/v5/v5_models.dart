import 'dart:convert';
import '../../config/app_config.dart';
import '../../config/cleer_rules.dart';

// v5 domain models (plain immutable classes, JSON from AppSync). Export from cleer_core.dart:
//   export 'models/v5/v5_models.dart';
//   export 'src/repositories/api/v5/v5_repositories.dart';

double _d(dynamic v) => v == null ? 0 : (v as num).toDouble();
double? _dn(dynamic v) => v == null ? null : (v as num).toDouble();
DateTime? _dt(dynamic v) => v == null ? null : DateTime.tryParse(v as String)?.toLocal();
List<String> _sl(dynamic v) => v == null ? const [] : (v as List).whereType<String>().toList();

// ---------- Limits & identity ----------
enum KycTier { phone, nin, business }

// BOTH is the server's name for NIN and BVN both verified (CBN Tier 2, limits.ts). The app has no separate level for
// it yet, so it is shown as ID verified with the higher daily figure the server sends.
KycTier kycTierFrom(String? s) => switch (s) { 'NIN' || 'BOTH' => KycTier.nin, 'BUSINESS' => KycTier.business, _ => KycTier.phone };

class AccountLimit {
  const AccountLimit({required this.tier, required this.limit, required this.used, required this.remaining, this.nextTier, this.nextLimit});
  final KycTier tier;
  final double limit, used, remaining;
  final KycTier? nextTier;
  final double? nextLimit;

  bool allows(double amount) => amount.isFinite && amount > 0 &&
      (tier == KycTier.phone ? (amount * 100).round() < (remaining * 100).round() : (amount * 100).round() <= (remaining * 100).round());
  double get usedFraction => limit == 0 ? 1 : (used / limit).clamp(0, 1);
  /// The server gives a phone-only account no allowance where ID is required before the first transaction
  /// (production). Nothing has been used up: the account simply has not been verified yet.
  bool get idRequired => tier == KycTier.phone && limit <= 0;
  /// Nothing more can move until the account is verified: it has used its phone-only allowance, or never had one.
  bool get mustVerifyId => tier == KycTier.phone && used >= limit;

  factory AccountLimit.fromJson(Map<String, dynamic> j) => AccountLimit(
        tier: kycTierFrom(j['tier']), limit: _d(j['limit']), used: _d(j['used']), remaining: _d(j['remaining']),
        nextTier: j['nextTier'] == null ? null : kycTierFrom(j['nextTier']), nextLimit: _dn(j['nextLimit']));
}

/// The three tiers shown on the Verify ID screen. Daily limits (CBN tiered KYC), not lifetime.
class TierSpec {
  const TierSpec(this.tier, this.title, this.requirement, this.limit);
  final KycTier tier;
  final String title, requirement;
  /// The shared rule's figure. The account's own level and the next one come from the server (AccountLimit).
  final num limit;
  static const all = [
    TierSpec(KycTier.phone, 'Phone verified', 'Phone number confirmed', CleerRules.limitPhone),
    TierSpec(KycTier.nin, 'NIN verified', 'NIN or BVN + selfie', CleerRules.limitId),
    TierSpec(KycTier.business, 'Business', 'CAC registration (BN or RC)', CleerRules.limitBusiness),
  ];
}

enum IdentityStatus { verified, failed, manualReview }

class IdentityResult {
  const IdentityResult({required this.status, this.reason, this.legalFirstName, this.legalLastName, this.attemptsLeft,
      this.otherAccountPhone, this.otherAccountSince, this.otherAccountSameNumber = false});
  final IdentityStatus status;
  final String? reason, legalFirstName, legalLastName;
  final int? attemptsLeft;
  /// Sent only to the holder of an ID that another account is verified with (their selfie matched it): that
  /// account's number, already masked by the server, when it opened, and whether it is on this same number.
  final String? otherAccountPhone;
  final DateTime? otherAccountSince;
  final bool otherAccountSameNumber;
  /// The person has been shown to own another account, rather than only told the ID is in use.
  bool get ownsOtherAccount => otherAccountPhone != null && otherAccountPhone!.isNotEmpty;
  factory IdentityResult.fromJson(Map<String, dynamic> j) => IdentityResult(
        status: switch (j['status']) { 'VERIFIED' => IdentityStatus.verified, 'MANUAL_REVIEW' => IdentityStatus.manualReview, _ => IdentityStatus.failed },
        reason: j['reason'], legalFirstName: j['legalFirstName'], legalLastName: j['legalLastName'], attemptsLeft: j['attemptsLeft'],
        otherAccountPhone: j['otherAccountPhone'], otherAccountSince: _dt(j['otherAccountSince']), otherAccountSameNumber: j['otherAccountSameNumber'] == true);

  String get reasonText => switch (reason) {
        'UNDERAGE' => 'Cleer is available to people aged 18 or older.',
        'DOB_UNVERIFIED' => 'We couldn’t confirm your date of birth from the identity provider. Contact support.',
        'IDENTITY_LINK_REQUIRED' => 'We couldn’t finish this check. Try again with your NIN or BVN.',
        'IDENTITY_IN_USE' || 'BVN_IN_USE' => 'This identity is already linked to another Cleer account. Contact support if this is you.',
        'NIN_NOT_FOUND' => 'We couldn’t find that NIN. Check the 11 digits (dial *346# to get it).',
        'NAME_MISMATCH' => 'The name on your NIN doesn’t match your Cleer account. We’ll review it manually.',
        'FACE_MISMATCH' => 'Your selfie didn’t match your NIN photo. Try again in good light, no glasses or cap.',
        'LIVENESS_FAILED' => 'We couldn’t confirm a live selfie. Hold the phone at eye level and try again.',
        'NIN_IN_USE' => 'This NIN is already linked to another Cleer account. Contact support if this is you.',
        'ALREADY_IN_REVIEW' => 'Your NIN is already being reviewed. We’ll notify you within 24 hours.',
        'ATTEMPT_LIMIT' => 'You’ve used today’s 3 tries. Our team will look at your ID and contact you within 24 hours.',
        'POSSIBLE_DUPLICATE' => 'We need to check a few details before we verify you. Our team will contact you within 24 hours.',
        'FACE_CHECK_UNAVAILABLE' => 'We found your ID but couldn’t compare your selfie automatically. Our team will check it within 24 hours.',
        'FACE_NOT_DETECTED' => 'We couldn’t see your face clearly. Face the light, take off glasses or cap, and fit your face in the oval.',
        'MULTIPLE_FACES' => 'We saw more than one face. Make sure only your face is in the frame, with a plain wall behind you.',
        _ => 'Verification didn’t go through. Please try again.',
      };
}

/// The masked record shown before the selfie: initials, an age band, the state and the last 3 digits. Never the
/// full name or date of birth; those come only after the face match ([IdentityResult]). [found] is false for every
/// refusal alike (not found, used up, unavailable), and the flow then goes straight to the selfie.
class IdentityPreview {
  const IdentityPreview({required this.found, this.maskedName, this.ageBand, this.state, this.idLast3});
  final bool found;
  final String? maskedName, ageBand, state, idLast3;
  bool get showable => found && (maskedName?.isNotEmpty ?? false);
  factory IdentityPreview.fromJson(Map<String, dynamic> j) => IdentityPreview(found: j['found'] == true,
      maskedName: j['maskedName'] as String?, ageBand: j['ageBand'] as String?, state: j['state'] as String?, idLast3: j['idLast3'] as String?);
}

class BusinessLookup {
  const BusinessLookup({required this.found, this.registeredName, this.registryStatus, this.type, this.number, this.nameOnRecord});
  final bool found;
  /// Whether the caller's legal name is among the people on the record. Null when the lookup did not check.
  final bool? nameOnRecord;
  final String? registeredName, registryStatus, type, number;
  factory BusinessLookup.fromJson(Map<String, dynamic> j) => BusinessLookup(found: j['found'] == true, registeredName: j['registeredName'], registryStatus: j['registryStatus'], type: j['type'], number: j['number'], nameOnRecord: j['nameOnRecord'] as bool?);
}

enum BusinessStatus { submitted, underReview, approved, rejected }

class BusinessVerificationInfo {
  const BusinessVerificationInfo({required this.id, required this.type, required this.number, required this.status, this.registeredName, this.reviewNote});
  final String id, type, number;
  final BusinessStatus status;
  final String? registeredName, reviewNote;
  factory BusinessVerificationInfo.fromJson(Map<String, dynamic> j) => BusinessVerificationInfo(
        id: j['id'], type: j['type'], number: j['number'], registeredName: j['registeredName'], reviewNote: j['reviewNote'],
        status: switch (j['status']) { 'APPROVED' => BusinessStatus.approved, 'REJECTED' => BusinessStatus.rejected, 'UNDER_REVIEW' => BusinessStatus.underReview, _ => BusinessStatus.submitted });
}

// ---------- Delivery ----------
enum DeliveryMethod { courier, rider, bus, meetup }
/// [returning]: a rider couldn't deliver and is taking the parcel back; [returned]: the seller has it back.
enum ShipmentStatus { created, booked, pickedUp, inTransit, atPark, outForDelivery, delivered, confirmed, issue, failed, cancelled, returning, returned }

/// What a delivery supports, decided by the server (functions/shared/delivery-rules.ts) and sent with it.
/// [unknown] is shown read-only: an app older than the server never guesses that a new kind is a courier.
enum DeliveryKind { meetup, rider, courierBooked, courierPractice, ownWaybill, bus, unknown }

extension DeliveryKindRules on DeliveryKind {
  /// A handover code exists only where a person (the seller at a meetup, a rider, the practice courier) takes it.
  bool get usesHandoverCode => this == DeliveryKind.meetup || this == DeliveryKind.rider;
}

DeliveryKind deliveryKindFrom(String? s) => switch (s) {
      'MEETUP' => DeliveryKind.meetup, 'RIDER' => DeliveryKind.rider, 'COURIER_BOOKED' => DeliveryKind.courierBooked,
      'COURIER_PRACTICE' => DeliveryKind.courierPractice, 'OWN_WAYBILL' => DeliveryKind.ownWaybill, 'BUS' => DeliveryKind.bus, _ => DeliveryKind.unknown };

/// For a reply that carries no kind (sample data, an older server): the same reading of stored facts as the server's.
DeliveryKind deliveryKindOf({required String? method, String? provider, bool externalTracking = false}) => switch (method) {
      'MEETUP' => DeliveryKind.meetup, 'RIDER' => DeliveryKind.rider, 'BUS' => DeliveryKind.bus,
      'COURIER' when externalTracking => DeliveryKind.ownWaybill,
      'COURIER' when provider == 'mock' => DeliveryKind.courierPractice,
      'COURIER' when provider == 'fez' || provider == 'shipbubble' => DeliveryKind.courierBooked,
      _ => DeliveryKind.unknown };

DeliveryMethod deliveryMethodFrom(String? s) => switch (s) { 'RIDER' => DeliveryMethod.rider, 'BUS' => DeliveryMethod.bus, 'MEETUP' => DeliveryMethod.meetup, _ => DeliveryMethod.courier };
ShipmentStatus shipmentStatusFrom(String? s) => switch (s) {
      'BOOKED' => ShipmentStatus.booked, 'PICKED_UP' => ShipmentStatus.pickedUp, 'IN_TRANSIT' => ShipmentStatus.inTransit, 'AT_PARK' => ShipmentStatus.atPark,
      'OUT_FOR_DELIVERY' => ShipmentStatus.outForDelivery, 'DELIVERED' => ShipmentStatus.delivered, 'CONFIRMED' => ShipmentStatus.confirmed,
      'ISSUE' => ShipmentStatus.issue, 'FAILED' => ShipmentStatus.failed, 'CANCELLED' => ShipmentStatus.cancelled,
      'RETURNING' => ShipmentStatus.returning, 'RETURNED' => ShipmentStatus.returned, _ => ShipmentStatus.created };

class Place {
  const Place({required this.name, this.address, this.lat, this.lng, this.kind});
  final String name;
  final String? address, kind;
  final double? lat, lng;
  factory Place.fromJson(Map<String, dynamic> j) => Place(name: j['name'], address: j['address'], lat: _dn(j['lat']), lng: _dn(j['lng']), kind: j['kind']);
  Map<String, dynamic> toJson() => {'name': name, 'address': address, 'lat': lat, 'lng': lng, 'kind': kind};
}

class Shipment {
  const Shipment({required this.id, required this.agreementId, required this.method, required this.status, this.provider, this.trackingUrl, this.externalTracking = false, this.destinationCountry, this.riderName, this.riderPhone, this.riderRef,
      this.busCompany, this.originPark, this.destinationPark, this.waybillNumber, this.hasPackingVideo = false, this.meetupPlace, this.meetupAt, this.riderPhoneType, this.busPlate, this.busDriverPhone, this.busAgentPhone, this.meetupWaitMinutes, this.meetupFlexible = true, this.eta, this.lastLat, this.lastLng, this.lastLocationAt, this.deliveredAt, this.confirmedAt, DeliveryKind? kind, this.issueOpenAt, this.pickupAddress, this.bookingRef}) : _kind = kind;
  /// The courier's own number for a booking Cleer made (their waybill), shown to the seller as the booking number.
  final String? bookingRef;
  final String id, agreementId;
  final DeliveryKind? _kind;
  /// What this delivery supports. Sent by the server; worked out from the stored facts only when it is missing.
  DeliveryKind get kind => _kind ?? deliveryKindOf(method: method.name.toUpperCase(), provider: provider, externalTracking: externalTracking);
  /// When someone reported a problem. The status keeps following the delivery.
  final DateTime? issueOpenAt;
  final DeliveryMethod method;
  final ShipmentStatus status;
  final bool externalTracking;
  final String? destinationCountry;
  final String? provider, trackingUrl, riderName, riderPhone, riderRef, busCompany, originPark, destinationPark, waybillNumber;
  /// SMART (SMS link), BASIC (USSD and SMS) or VOICE (Cleer calls the rider).
  final String? riderPhoneType;
  /// Where a rider collects, as the rider's page shows it. Null when the seller hasn't given one.
  final String? pickupAddress;
  final String? busPlate, busDriverPhone, busAgentPhone;
  final int? meetupWaitMinutes;
  final bool meetupFlexible;
  final bool hasPackingVideo;
  final Place? meetupPlace;
  final DateTime? meetupAt, eta, lastLocationAt, deliveredAt, confirmedAt;
  final double? lastLat, lastLng;

  bool get isActive => !{ShipmentStatus.confirmed, ShipmentStatus.cancelled, ShipmentStatus.failed, ShipmentStatus.returned}.contains(status);
  /// The courier's name for people: never an internal id like "fez". Null for the practice courier and non-couriers.
  String? get courierLabel => switch (kind) {
        DeliveryKind.courierBooked => const {'fez': 'Fez Delivery', 'shipbubble': 'Shipbubble'}[provider] ?? provider,
        DeliveryKind.ownWaybill => provider,
        _ => null,
      };
  bool get awaitingBuyer => status == ShipmentStatus.delivered || status == ShipmentStatus.atPark;

  factory Shipment.fromJson(Map<String, dynamic> j) => Shipment(
        id: j['id'], agreementId: j['agreementId'], method: deliveryMethodFrom(j['method']), status: shipmentStatusFrom(j['status']),
        kind: j['kind'] is String ? deliveryKindFrom(j['kind']) : deliveryKindOf(method: j['method'], provider: j['provider'], externalTracking: j['externalTracking'] == true),
        issueOpenAt: _dt(j['issueOpenAt']),
        provider: j['provider'], trackingUrl: j['trackingUrl'], externalTracking: j['externalTracking'] == true, destinationCountry: j['destinationCountry'], riderName: j['riderName'], riderPhone: j['riderPhone'], riderRef: j['riderRef'],
        busCompany: j['busCompany'], originPark: j['originPark'], destinationPark: j['destinationPark'], waybillNumber: j['waybillNumber'],
        hasPackingVideo: j['packingVideoKey'] != null || j['hasPackingVideo'] == true,
        meetupPlace: j['meetupPlace'] == null ? null : Place.fromJson(Map<String, dynamic>.from(j['meetupPlace'])), meetupAt: _dt(j['meetupAt']),
        pickupAddress: j['pickup'] is Map ? (j['pickup']['address'] ?? j['pickup']['name']) as String? : null,
        bookingRef: j['providerRef'] as String?,
        riderPhoneType: j['riderPhoneType'], busPlate: j['busPlate'], busDriverPhone: j['busDriverPhone'], busAgentPhone: j['busAgentPhone'],
        meetupWaitMinutes: (j['meetupWaitMinutes'] as num?)?.toInt(), meetupFlexible: j['meetupFlexible'] != false,
        eta: _dt(j['eta']), lastLat: _dn(j['lastLat']), lastLng: _dn(j['lastLng']), lastLocationAt: _dt(j['lastLocationAt']),
        deliveredAt: _dt(j['deliveredAt']), confirmedAt: _dt(j['confirmedAt']));
}

class DeliveryEvent {
  const DeliveryEvent({required this.id, required this.type, required this.source, required this.occurredAt, this.note, this.mediaKeys = const [], this.lat, this.lng, this.hash});
  final String id, type, source;
  final DateTime occurredAt;
  final String? note, hash;
  final List<String> mediaKeys;
  final double? lat, lng;
  factory DeliveryEvent.fromJson(Map<String, dynamic> j) => DeliveryEvent(id: j['id'], type: j['type'], source: j['source'], occurredAt: _dt(j['occurredAt'])!, note: j['note'], mediaKeys: _sl(j['mediaKeys']), lat: _dn(j['lat']), lng: _dn(j['lng']), hash: j['hash']);

  String get title => switch (type) {
        'BOOKED' => 'Courier booked', 'RIDER_ASSIGNED' => 'Rider assigned', 'PICKED_UP' => 'Parcel collected', 'LOCATION' => 'Location update',
        'LOADED' => 'Loaded on bus', 'DEPARTED' => 'Left the park', 'AT_PARK' => 'Arrived at park', 'OUT_FOR_DELIVERY' => 'On the way',
        'DELIVERED' => 'Courier marked delivered', 'CODE_CONFIRMED' => 'Delivered with the buyer’s code', 'BUYER_CONFIRMED' => 'Buyer confirmed receipt',
        'PACKING_PHOTO' => 'Packing photos', 'PACKING_VIDEO' => 'Packing video', 'WAYBILL' => 'Waybill uploaded', 'HANDOVER_PHOTO' => 'Handover photo',
        'MEETUP_SET' => 'Meetup arranged', 'MEETUP_CHECKIN' => 'Checked in at meetup', 'MEETUP_CHECKLIST' => 'Item checked', 'ISSUE' => 'Problem reported',
        'RIDER_PHOTO' => 'Rider photo', 'MEETUP_LATE' => 'Running late', 'NOT_ARRIVED' => 'Buyer says not arrived yet',
        'FAILED' => 'Delivery failed', 'CANCELLED' => 'Delivery cancelled', 'ADMIN_NOTE' => 'Note from Cleer',
        // A rider's job (RWA-Everyone), and steps that used to show as their raw names.
        'RIDER_ACCEPTED' => 'Rider accepted the job', 'RIDER_FEE_SECURED' => 'Rider’s fee secured', 'RIDER_AT_PICKUP' => 'Rider arrived at pickup',
        'AT_DOOR' => 'At the buyer’s gate', 'NOT_DELIVERED' => 'Couldn’t deliver', 'RETURNED' => 'Back with the seller', 'NO_SHOW' => 'Didn’t come',
        'MEETUP_PROPOSED' => 'New meetup suggested', 'MEETUP_LEFT' => 'Left the meetup',
        _ => 'Delivery update' };
  /// Sent by the rider or the courier. Only these say where the parcel is; a buyer's or seller's own position does not.
  bool get fromCarrier => source == 'COURIER_API' || source.startsWith('RIDER_');
  String get sourceText => switch (source) {
        'COURIER_API' => 'Courier', 'RIDER_USSD' => 'Rider · USSD', 'RIDER_SMS' => 'Rider · SMS', 'RIDER_VOICE' => 'Rider · call', 'RIDER_WEB' => 'Rider · web', 'RIDER_WHATSAPP' => 'Rider · WhatsApp',
        'SELLER_APP' => 'Seller', 'BUYER_APP' => 'Buyer', 'PARK_OFFICE' => 'Park office', 'ADMIN' => 'Cleer', 'TRUSTED_PERSON' => 'Trusted person', _ => 'Cleer' };
}

class CourierQuote {
  const CourierQuote({required this.provider, required this.serviceName, required this.price, required this.quoteId, this.etaHours, this.quoteToken, double? total, this.withinPaid = true, this.paidService = false, String? providerName}) : total = total ?? price, _providerName = providerName;
  final String provider, serviceName, quoteId;
  final String? _providerName;
  /// The courier's name for people ("Fez Delivery"), never an internal id like "fez" or "mock".
  String get providerName => _providerName ?? switch (provider) { 'fez' => 'Fez Delivery', 'mock' => 'Practice courier', 'shipbubble' => 'Shipbubble', _ => provider };
  final double price;
  /// Everything this delivery costs whoever pays: the courier's price plus any cover and service charge.
  final double total;
  /// When the buyer already paid for delivery: whether that payment covers this option, and whether it is the one they chose.
  final bool withinPaid, paidService;
  final double? etaHours;
  /// Server signature binding this quote's price and addresses. Booking sends it back unchanged.
  final String? quoteToken;
  factory CourierQuote.fromJson(Map<String, dynamic> j) => CourierQuote(provider: j['provider'], serviceName: j['serviceName'], price: _d(j['price']), quoteId: j['quoteId'] as String? ?? '', etaHours: _dn(j['etaHours']), quoteToken: j['quoteToken'] as String?,
      total: _dn(j['totalNgn']), withinPaid: j['withinPaid'] != false, paidService: j['paidService'] == true, providerName: j['providerName'] as String?);
}

// ---------- Disputes ----------
class DisputeEvidenceItem {
  const DisputeEvidenceItem({required this.id, required this.side, required this.kind, required this.createdAt, this.key, this.note});
  final String id, side, kind;
  final String? key, note;
  final DateTime createdAt;
  factory DisputeEvidenceItem.fromJson(Map<String, dynamic> j) => DisputeEvidenceItem(id: j['id'], side: j['side'] ?? 'SYSTEM', kind: j['kind'] ?? 'NOTE', key: j['key'], note: j['note'], createdAt: _dt(j['createdAt']) ?? DateTime.now());
}

class DisputeMessageItem {
  const DisputeMessageItem({required this.id, required this.senderId, required this.senderRole, required this.body, required this.createdAt, this.senderName});
  final String id, senderId, senderRole, body;
  final String? senderName;
  final DateTime createdAt;
  factory DisputeMessageItem.fromJson(Map<String, dynamic> j) => DisputeMessageItem(id: j['id'], senderId: j['senderId'], senderRole: j['senderRole'] ?? 'SYSTEM', body: j['body'], senderName: j['senderName'], createdAt: _dt(j['createdAt']) ?? DateTime.now());
}

/// A dispute's return details: one JSON field (server return-shipping.ts), sent as a JSON string or a map.
Map<String, dynamic> _returnInfo(Map<String, dynamic> j) {
  final v = j['returnInfo'];
  if (v is Map) return Map<String, dynamic>.from(v);
  if (v is String && v.isNotEmpty) {
    try {
      final d = jsonDecode(v);
      if (d is Map) return Map<String, dynamic>.from(d);
    } catch (_) {}
  }
  return const {};
}

class DisputeCase {
  const DisputeCase({required this.id, required this.agreementId, required this.reason, required this.status, required this.stage, this.description, this.respondentId, this.raisedById, this.respondBy, this.decision, this.decisionNote, this.isLateClaim = false, this.splitPercentToSeller, this.decidedAt, this.awaitingReturn = false, this.returnPayer, this.returnBookRequestedAt, this.returnState, this.returnPrice, this.returnPaymentAmount, this.returnPaymentId, this.returnPayDueAt, this.openedAt});
  final String id, agreementId, reason, status, stage;
  /// When the issue was reported: Cleer decides within [CleerRules.disputeDecision] of it.
  final DateTime? openedAt;
  /// When Cleer's decision is due: [openedAt] plus the decision window.
  DateTime? get decisionBy => openedAt?.add(CleerRules.disputeDecision);
  /// For a SPLIT decision: the seller's share of the item price, in percent (10 to 90). The buyer gets the rest back.
  final int? splitPercentToSeller;
  final DateTime? decidedAt;
  /// The seller agreed to refund after sending the item: the buyer sends it back first (staff arrange the return).
  final bool awaitingReturn;
  /// Edge-Del-Return: 'SELLER' (a wrong or faulty item) or 'BUYER' (they asked to cancel) pays the return courier.
  final String? returnPayer;
  final DateTime? returnBookRequestedAt;
  bool get sellerPaysReturn => returnPayer != 'BUYER';
  /// WAITING_FOR_SELLER | BOOKED | BACK (server return-shipping.ts); the courier price, the seller's payment and its due time.
  final String? returnState;
  final double? returnPrice;
  final double? returnPaymentAmount;
  final String? returnPaymentId;
  final DateTime? returnPayDueAt;
  final String? description, respondentId, raisedById, decision, decisionNote;
  final DateTime? respondBy;
  final bool isLateClaim;
  bool get isOpen => status == 'OPEN' || status == 'UNDER_REVIEW';
  factory DisputeCase.fromJson(Map<String, dynamic> j) => DisputeCase(id: j['id'], agreementId: j['agreementId'], reason: j['reason'], status: j['status'] ?? 'OPEN', stage: j['stage'] ?? 'AWAITING_RESPONSE',
      description: j['description'], respondentId: j['respondentId'], raisedById: j['raisedById'], respondBy: _dt(j['respondBy']), decision: j['decision'], decisionNote: j['decisionNote'], isLateClaim: j['isLateClaim'] == true,
      splitPercentToSeller: (j['splitPercentToSeller'] as num?)?.toInt(), decidedAt: _dt(j['decidedAt']), awaitingReturn: j['awaitingReturn'] == true,
      returnPayer: j['returnPayer'] as String?, returnBookRequestedAt: _dt(j['returnBookRequestedAt']),
      returnState: j['returnState'] as String?, returnPrice: (_returnInfo(j)['price'] as num?)?.toDouble(), returnPaymentId: _returnInfo(j)['paymentId'] as String?,
      returnPaymentAmount: (_returnInfo(j)['paymentAmount'] as num?)?.toDouble(),
      returnPayDueAt: _dt(_returnInfo(j)['payDueAt']), openedAt: _dt(j['createdAt']));
}

// ---------- Storefront ----------
class StorefrontEligibility {
  const StorefrontEligibility({required this.eligible, required this.ninVerified, required this.completedCount, required this.trustScore, required this.lostDisputes, required this.missing});
  final bool eligible, ninVerified;
  final int completedCount, trustScore, lostDisputes;
  final List<String> missing;
  factory StorefrontEligibility.fromJson(Map<String, dynamic> j) => StorefrontEligibility(eligible: j['eligible'] == true, ninVerified: j['ninVerified'] == true, completedCount: j['completedCount'] ?? 0, trustScore: j['trustScore'] ?? 0, lostDisputes: j['lostDisputes'] ?? 0, missing: _sl(j['missing']));
}

class StoreListing {
  const StoreListing({required this.id, required this.title, required this.price, required this.category, this.description, this.preOrderDeliveryDate, this.bookingStartsAt, this.priceDropAmount, this.priceDropEndsAt, this.photoKeys = const [], this.stock, this.deliveryMethods = const [], this.active = true, this.soldCount = 0, this.collection, this.tag, this.bundleItems = const [], this.videoKey, this.boostedUntil, this.weightKg, this.ownDeliveryFee, this.ownDeliveryDays, this.callOutFee, this.partsIncluded, this.priceKind});
  /// Packed weight of one unit. Courier prices can be shown to buyers only when this is set.
  final double? weightKg;
  /// The shop's own rider (storefront-action shared/listing-terms.ts): its fee, and 0 (today) to 7 days.
  final double? ownDeliveryFee;
  final int? ownDeliveryDays;
  /// A service: call-out fee paid with the job, whether parts are in the price, and FIXED or QUOTE (priced after a look).
  final double? callOutFee;
  final bool? partsIncluded;
  final String? priceKind;
  bool get quoteOnly => priceKind == 'QUOTE';
  /// Paid boost end. Shown first in Find a product until then.
  final DateTime? boostedUntil;
  /// Short product video in the seller's shop folder.
  final String? videoKey;
  final String id, title, category;
  /// A bundle: (listing id, how many) of each item inside. Empty for an ordinary listing.
  final List<({String listingId, int quantity})> bundleItems;
  bool get isBundle => bundleItems.length >= 2;
  /// The seller's own shelf (Phones, Laptops…) and a short label shown on the card (UK used…).
  final String? collection, tag;
  final String? description, preOrderDeliveryDate, bookingStartsAt, priceDropEndsAt;
  final double? priceDropAmount;

  double priceAt(DateTime now) {
    final ends = DateTime.tryParse(priceDropEndsAt ?? '');
    final reduced = priceDropAmount;
    return reduced != null && ends != null && ends.isAfter(now) ? reduced : price;
  }
  final double price;
  final List<String> photoKeys, deliveryMethods;
  final int? stock;
  final bool active;
  final int soldCount;
  factory StoreListing.fromJson(Map<String, dynamic> j) => StoreListing(id: j['id'], title: j['title'], price: _d(j['price']), priceDropAmount: (j['priceDropAmount'] as num?)?.toDouble(), priceDropEndsAt: j['priceDropEndsAt'] as String?, category: j['category'] ?? 'physical_goods', description: j['description'],
      photoKeys: ((j['photos'] as List?) ?? []).map((p) => (p as Map)['key'] as String).toList(), stock: j['stock'], preOrderDeliveryDate: j['preOrderDeliveryDate'] as String?, bookingStartsAt: j['bookingStartsAt'] as String?, deliveryMethods: _sl(j['deliveryMethods']), active: j['active'] != false, soldCount: j['soldCount'] ?? 0, collection: j['collection'] as String?, tag: j['tag'] as String?,
      videoKey: j['videoKey'] as String?,
      weightKg: (j['weightKg'] as num?)?.toDouble(),
      ownDeliveryFee: (j['ownDeliveryFee'] as num?)?.toDouble(),
      ownDeliveryDays: (j['ownDeliveryDays'] as num?)?.toInt(),
      callOutFee: (j['callOutFee'] as num?)?.toDouble(),
      partsIncluded: j['partsIncluded'] as bool?,
      priceKind: j['priceKind'] as String?,
      boostedUntil: DateTime.tryParse('${j['boostedUntil'] ?? ''}'),
      bundleItems: [for (final b in (j['bundleItems'] as List? ?? const [])) (listingId: '${(b as Map)['listingId']}', quantity: (b['quantity'] as num?)?.toInt() ?? 1)]);
}

class Storefront {
  const Storefront({required this.id, required this.ownerId, required this.handle, required this.name, required this.status, this.bio, this.city, this.whatsapp, this.instagram, this.isRegisteredBusiness = false, this.verifiedSellerName, this.views = 0, this.listings = const [], this.deliveryInfo, this.returnsInfo, this.hours, this.createdAt, this.courierReady = false, this.offerPickup = false, this.hideSoldOut = false, this.bookingNoShowOff = false, this.logoKey, this.nameChangedAt});
  /// The shop's picture or logo in storage; without one the shop shows its initials.
  final String? logoKey;
  /// When the name last changed. It may change once every [CleerRules.shopNameChangeDays] days.
  final DateTime? nameChangedAt;
  /// The shop has saved where couriers collect from, so buyers can be shown courier prices before paying.
  final bool courierReady;
  /// Buyers may collect from the shop instead of delivery (Store-Location).
  final bool offerPickup;
  /// Autopilot: sold-out items are hidden from the shop page instead of shown as sold out.
  final bool hideSoldOut;
  /// Biz-Bookings: new bookings carry no no-show claim (nor the late-cancel share).
  final bool bookingNoShowOff;
  final String id, ownerId, handle, name, status;
  final String? deliveryInfo, returnsInfo, hours;
  final DateTime? createdAt;
  final String? bio, city, whatsapp, instagram, verifiedSellerName;
  final bool isRegisteredBusiness;
  final int views;
  final List<StoreListing> listings;
  String get url => '${AppConfig.publicBaseUrl}/s/$handle';
  bool get isLive => status == 'LIVE';
  factory Storefront.fromJson(Map<String, dynamic> j, [List<StoreListing> listings = const []]) => Storefront(id: j['id'], courierReady: j['courierReady'] == true, offerPickup: j['offerPickup'] == true, hideSoldOut: j['hideSoldOut'] == true, bookingNoShowOff: j['bookingNoShowOff'] == true, ownerId: j['ownerId'], handle: j['handle'], name: j['name'], status: j['status'] ?? 'DRAFT', bio: j['bio'], city: j['city'], whatsapp: j['whatsapp'], instagram: j['instagram'], isRegisteredBusiness: j['isRegisteredBusiness'] == true, verifiedSellerName: j['verifiedSellerName'] as String?, views: j['views'] ?? 0, listings: listings, deliveryInfo: j['deliveryInfo'] as String?, returnsInfo: j['returnsInfo'] as String?, hours: j['hours'] as String?, createdAt: _dt(j['createdAt']), logoKey: j['logo'] is Map ? (j['logo'] as Map)['key'] as String? : null, nameChangedAt: DateTime.tryParse('${j['nameChangedAt'] ?? ''}'));
}

// ---------- Chat ----------
enum ChatKind { text, photo, system, warning }

class ChatMessage {
  const ChatMessage({required this.id, required this.senderId, required this.kind, required this.createdAt, this.body, this.photoKey, this.flagged = false, this.flagReason, this.aboutUserId});
  final String id, senderId;
  final ChatKind kind;
  final String? body, photoKey;

  /// On a WARNING: what was caught (FAKE_STAFF, PAY_DIRECT, ACCOUNT_NUMBER…), and who sent the message it is about.
  final String? flagReason, aboutUserId;
  final bool flagged;
  final DateTime createdAt;
  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(id: j['id'], senderId: j['senderId'],
      kind: switch (j['kind']) { 'PHOTO' => ChatKind.photo, 'SYSTEM' => ChatKind.system, 'WARNING' => ChatKind.warning, _ => ChatKind.text },
      body: j['body'], photoKey: (j['photo'] as Map?)?['key'], flagged: j['flagged'] == true, flagReason: j['flagReason'] as String?, aboutUserId: j['aboutUserId'] as String?,
      createdAt: _dt(j['createdAt']) ?? DateTime.now());
}
