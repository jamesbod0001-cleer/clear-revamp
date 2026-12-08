import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/models/v5/v5_models.dart';

/// The steps of a parcel shipped abroad, from the delivery's own records: what happened, when, and who recorded it.
/// Later steps are listed without a time until they happen.
enum AbroadStepKind { paid, packed, handedOver, carrierScan, customs, delivered, check }

/// Who recorded a step: the seller in the app, the carrier's own feed, the buyer, or Cleer.
enum AbroadStepBy { cleer, seller, carrier, buyer }

class AbroadStep {
  const AbroadStep(this.kind, {this.at, this.by, this.note, this.until, bool? done}) : _done = done;
  final AbroadStepKind kind;

  /// When it happened; null for a step still to come.
  final DateTime? at;
  final AbroadStepBy? by;

  /// A carrier scan's own words ("Arrived at hub, Heathrow").
  final String? note;

  /// For the buyer's check: when the time to check runs out.
  final DateTime? until;
  final bool? _done;
  bool get done => _done ?? at != null;
}

AbroadStepBy _by(DeliveryEvent e) => e.fromCarrier
    ? AbroadStepBy.carrier
    : switch (e.source) { 'BUYER_APP' => AbroadStepBy.buyer, 'SELLER_APP' || 'SELLER' => AbroadStepBy.seller, _ => AbroadStepBy.cleer };

/// The timeline the tracking screen shows. [paid] is whether the buyer's money is held (any state from funded on).
List<AbroadStep> abroadSteps({required List<DeliveryEvent> events, required bool paid, DateTime? paidAt, Duration? checkWindow}) {
  final sorted = [...events]..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
  DeliveryEvent? first(Set<String> types) {
    for (final e in sorted) {
      if (types.contains(e.type)) return e;
    }
    return null;
  }

  final packed = first(const {'PACKING_PHOTO', 'PACKING_VIDEO'});
  final handed = first(const {'WAYBILL', 'PICKED_UP'});
  final delivered = first(const {'DELIVERED', 'BUYER_CONFIRMED', 'CODE_CONFIRMED'});
  final scans = [
    for (final e in sorted)
      if (e.fromCarrier && e != handed && e != delivered && !const {'PACKING_PHOTO', 'PACKING_VIDEO'}.contains(e.type)) e,
  ];
  final window = checkWindow ?? CleerRules.internationalInspection;
  return [
    AbroadStep(AbroadStepKind.paid, at: paid ? paidAt : null, by: AbroadStepBy.cleer, done: paid),
    AbroadStep(AbroadStepKind.packed, at: packed?.occurredAt, by: packed == null ? AbroadStepBy.seller : _by(packed)),
    AbroadStep(AbroadStepKind.handedOver, at: handed?.occurredAt, by: handed == null ? AbroadStepBy.seller : _by(handed), note: handed?.note),
    for (final s in scans) AbroadStep(AbroadStepKind.carrierScan, at: s.occurredAt, by: AbroadStepBy.carrier, note: s.note ?? s.title),
    if (delivered == null) const AbroadStep(AbroadStepKind.customs, by: AbroadStepBy.carrier),
    AbroadStep(AbroadStepKind.delivered, at: delivered?.occurredAt, by: delivered == null ? AbroadStepBy.carrier : _by(delivered)),
    AbroadStep(AbroadStepKind.check, by: AbroadStepBy.buyer, until: delivered?.occurredAt.add(window), done: false),
  ];
}

/// The packing proof the seller recorded inside Cleer: the photos and video, when and where, and the fingerprint
/// kept with them so they can't be swapped later.
class PackingProof {
  const PackingProof({this.photo, this.video});
  final DeliveryEvent? photo, video;
  bool get any => photo != null || video != null;
  DeliveryEvent? get first => photo ?? video;
  bool get hasPlace => (photo?.lat ?? video?.lat) != null;

  /// The first characters of the stored fingerprint, for people to compare.
  String? get fingerprint {
    final h = photo?.hash ?? video?.hash;
    if (h == null || h.isEmpty) return null;
    return h.length <= 8 ? h.toUpperCase() : h.substring(0, 8).toUpperCase();
  }

  static PackingProof from(List<DeliveryEvent> events) {
    DeliveryEvent? last(String t) {
      DeliveryEvent? out;
      for (final e in events) {
        if (e.type == t) out = e;
      }
      return out;
    }

    return PackingProof(photo: last('PACKING_PHOTO'), video: last('PACKING_VIDEO'));
  }
}

/// Lagos is UTC+1 all year.
DateTime lagosTime(DateTime t) => toLagos(t);
