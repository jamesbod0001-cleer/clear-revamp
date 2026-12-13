import 'package:cleer_core/utils/fee_calculator.dart';

/// Find's Product / Service switch (Nearby, Nearby-Service). The server searches listings of that kind.
enum FindKind { product, service }

/// Find-Edit-Service: whether the price is to include parts.
enum JobIncludes { partsAndLabour, labourOnly }

/// Find-Edit-Service: when the job is needed.
enum JobWhen { soon, thisWeek, date }

/// What the buyer is looking for, as Find-Edit / Find-Edit-Service fill it in and the "Here's what we're looking
/// for" card shows it. [radiusKm] null with [wholeArea] true is "Anywhere in Lagos"; both null is "as searched".
class FindRequest {
  const FindRequest({
    this.kind = FindKind.product,
    this.item = '',
    this.type = '',
    this.where = '',
    this.radiusKm,
    this.wholeArea = false,
    this.budget,
    this.includes = JobIncludes.partsAndLabour,
    this.when = JobWhen.soon,
    this.date,
  });

  final FindKind kind;

  /// The item, or the job ("Fix a leaking kitchen sink").
  final String item;

  /// Product only: the type ("Long grain · any brand").
  final String type;

  /// Where, as shown ("Ikeja, Lagos").
  final String where;
  final int? radiusKm;
  final bool wholeArea;
  final int? budget;
  final JobIncludes includes;
  final JobWhen when;
  final DateTime? date;

  bool get isService => kind == FindKind.service;

  FindRequest copyWith({
    FindKind? kind,
    String? item,
    String? type,
    String? where,
    int? Function()? radiusKm,
    bool? wholeArea,
    int? Function()? budget,
    JobIncludes? includes,
    JobWhen? when,
    DateTime? Function()? date,
  }) =>
      FindRequest(
        kind: kind ?? this.kind,
        item: item ?? this.item,
        type: type ?? this.type,
        where: where ?? this.where,
        radiusKm: radiusKm == null ? this.radiusKm : radiusKm(),
        wholeArea: wholeArea ?? this.wholeArea,
        budget: budget == null ? this.budget : budget(),
        includes: includes ?? this.includes,
        when: when ?? this.when,
        date: date == null ? this.date : date(),
      );

  /// The structured details sent with a request to sellers (growth action wantedPost, `spec`).
  Map<String, dynamic> get spec => isService
      ? {
          'includes': includes == JobIncludes.partsAndLabour ? 'PARTS_AND_LABOUR' : 'LABOUR_ONLY',
          'when': switch (when) { JobWhen.soon => 'SOON', JobWhen.thisWeek => 'THIS_WEEK', JobWhen.date => date == null ? 'SOON' : 'DATE' },
          if (when == JobWhen.date && date != null) 'date': isoDay(date!),
        }
      : {if (type.trim().isNotEmpty) 'type': type.trim()};

  /// Reads a request's `kind` and `spec` back from the server (product-requests.ts requestView).
  static FindRequest fromWire({required String item, String? area, num? budget, Object? kind, Object? spec}) {
    final s = spec is Map ? spec : const {};
    final date = DateTime.tryParse('${s['date'] ?? ''}');
    return FindRequest(
      kind: kind == 'SERVICE' ? FindKind.service : FindKind.product,
      item: item,
      type: s['type'] is String ? s['type'] as String : '',
      where: area ?? '',
      budget: budget?.round(),
      includes: s['includes'] == 'LABOUR_ONLY' ? JobIncludes.labourOnly : JobIncludes.partsAndLabour,
      when: switch (s['when']) { 'THIS_WEEK' => JobWhen.thisWeek, 'DATE' when date != null => JobWhen.date, _ => JobWhen.soon },
      date: date,
    );
  }

  /// A total is over budget only when a budget was given.
  bool overBudget(num total) => budget != null && total > budget!;
}

String isoDay(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// How a Find result can reach the buyer, from what the shop and the listing say.
enum FindDelivery {
  /// A courier the buyer books at checkout: the price is shown there.
  courier,

  /// The shop's own rider at a price it set on the listing: added to the total, and to what the buyer pays.
  ownRider,

  /// The seller's own rider, or a meet-up: arranged with the seller.
  seller,

  /// Collect from the shop only.
  pickupOnly,

  /// A service: the provider comes to the buyer, or the buyer goes to them.
  service,

  /// The listing says nothing about delivery.
  unknown,
}

/// What a buyer would pay for one Find result, as far as the data goes: the price (the sale price while a sale
/// runs), a service's call-out fee, the shop's own rider fee where it set one, the payment fee on all of that (the buyer
/// pays it, the default on a shop order, worked out as at checkout), and the total. A courier is never guessed: it is
/// priced at checkout. A job priced after a look has no total: its price is an estimate.
class FindCost {
  const FindCost({required this.price, required this.fee, required this.delivery, this.deliveryFee = 0, this.deliveryDays, this.callOut = 0, this.estimate = false, this.partsIncluded});
  final double price, fee, deliveryFee, callOut;
  final FindDelivery delivery;

  /// The shop's own rider: 0 is today, 1 tomorrow.
  final int? deliveryDays;

  /// Priced after a look: [price] is where it starts, and nothing can be bought at it.
  final bool estimate;
  final bool? partsIncluded;
  double get total => ((price + callOut + deliveryFee + fee) * 100).round() / 100;
}

FindCost? findCost(Map<String, dynamic> result, {DateTime? now}) {
  final ends = DateTime.tryParse(result['saleEndsAt']?.toString() ?? '');
  final sale = result['salePrice'];
  final num? price = sale is num && (ends?.isAfter(now ?? DateTime.now()) ?? false) ? sale : result['price'] as num?;
  if (price == null || price <= 0) return null;
  final delivery = findDelivery(result);
  final callOut = (result['callOutFee'] as num?)?.toDouble() ?? 0;
  final rider = delivery == FindDelivery.ownRider ? (result['ownDeliveryFee'] as num).toDouble() : 0.0;
  final b = PaymentBreakdown.of(item: price.toDouble() + callOut, delivery: rider);
  return FindCost(
    price: price.toDouble(), fee: b.buyerFee, delivery: delivery, deliveryFee: rider, callOut: callOut,
    deliveryDays: delivery == FindDelivery.ownRider ? (result['ownDeliveryDays'] as num?)?.toInt() : null,
    estimate: result['priceKind'] == 'QUOTE', partsIncluded: result['partsIncluded'] as bool?,
  );
}

FindDelivery findDelivery(Map<String, dynamic> r) {
  if (r['category'] == 'service_work') return FindDelivery.service;
  final methods = [for (final m in r['delivery'] as List? ?? const []) '$m'];
  if (methods.contains('RIDER') && r['ownDeliveryFee'] is num) return FindDelivery.ownRider;
  if (methods.contains('COURIER') && r['courierReady'] == true) return FindDelivery.courier;
  if (methods.contains('RIDER') || methods.contains('MEETUP') || methods.contains('COURIER') || methods.contains('BUS')) return FindDelivery.seller;
  if (r['pickup'] == true) return FindDelivery.pickupOnly;
  return FindDelivery.unknown;
}
