// Made-to-order deposits and jobs paid in stages: the pure rules behind the deposit and staged-job screens.
// Mirror: amplify/functions/shared/order-terms.ts (validated when a deal is created, kept on Agreement.orderTerms).
// Every figure comes from CleerRules; dates are Lagos calendar days (UTC midnight DateTimes).

import 'package:cleer_core/config/cleer_rules.dart';

/// The Lagos calendar day of [t], as a UTC midnight.
DateTime lagosDay(DateTime t) {
  final l = toLagos(t);
  return DateTime.utc(l.year, l.month, l.day);
}

/// A calendar day as the server stores it: 2026-12-19.
String dayId(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

/// Reads a stored calendar day; null when it is not one.
DateTime? parseDayId(Object? v) {
  if (v is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v)) return null;
  final d = DateTime.tryParse('${v}T00:00:00Z');
  return d == null || dayId(d) != v ? null : d;
}

DateTime _addDays(DateTime day, int days) => DateTime.utc(day.year, day.month, day.day + days);

/// What a made-to-order job is for. Each kind has the usual deposit, or is paid in parts.
enum OrderKind { cake, owambeFood, asoEbi, makeup, photoVideo, entertainment, rentals, hair, other }

extension OrderKindRules on OrderKind {
  /// The usual deposit as a percent of the price, or null for kinds paid in parts.
  int? get depositPercent => CleerRules.depositDefaultPercent[name];

  /// The share of the price in each part, for kinds paid in parts.
  List<int>? get partPercents => switch (this) {
        OrderKind.owambeFood => CleerRules.eventPartPercents,
        OrderKind.asoEbi => CleerRules.tailorStagePercents,
        _ => null,
      };

  /// Kinds the seller sets freely ("You choose").
  bool get sellerChooses => this == OrderKind.other;

  /// An event paid in three dated parts (owambe food).
  bool get isEvent => this == OrderKind.owambeFood;

  /// A sewing job with measurements and a fitting.
  bool get isFitting => this == OrderKind.asoEbi;

  static OrderKind? fromId(Object? id) {
    for (final k in OrderKind.values) {
      if (k.name == id) return k;
    }
    return null;
  }
}

/// How the money in one stage of a job becomes the seller's.
enum StageTrigger {
  /// When the seller says they have started (to buy materials). The customer can still report a problem.
  onStart('START'),

  /// When the customer approves the work.
  onApproval('APPROVE'),

  /// On a date both agreed.
  onDate('DATE');

  const StageTrigger(this.id);
  final String id;

  static StageTrigger fromId(Object? id) => values.firstWhere((t) => t.id == id, orElse: () => StageTrigger.onApproval);
}

/// Splits [total] by [percents] in whole naira; the last part takes the remainder so the parts always add up.
List<double> splitByPercents(double total, List<int> percents) {
  if (percents.isEmpty) return const [];
  final out = <double>[];
  var used = 0.0;
  for (var i = 0; i < percents.length - 1; i++) {
    final part = (total * percents[i] / 100).roundToDouble();
    out.add(part);
    used += part;
  }
  out.add(((total - used) * 100).round() / 100);
  return out;
}

/// What happens to the money if the customer cancels now.
class CancelOutcome {
  const CancelOutcome({required this.backToBuyer, required this.sellerKeeps, required this.notOwed, required this.started});

  /// What goes back to the customer from what they paid.
  final double backToBuyer;

  /// What the seller keeps under the agreed terms.
  final double sellerKeeps;

  /// What the customer had still to pay and no longer owes.
  final double notOwed;

  /// The seller had already started (or the date the terms turn on has passed).
  final bool started;
}

/// One line of the cancellation terms: from [from] (null: from now) until the day before [until] (null: open), the
/// seller keeps [sellerKeeps].
class CancelTier {
  const CancelTier({this.from, this.until, required this.sellerKeeps});
  final DateTime? from, until;
  final double sellerKeeps;
}

/// A deposit now and the balance at collection.
class DepositPlan {
  const DepositPlan({required this.price, required this.percent, required this.collectionDay, required this.startDaysBefore});

  final double price;
  final int percent;

  /// The Lagos day the customer collects.
  final DateTime collectionDay;

  /// Days before collection the seller starts; the deposit becomes theirs that day.
  final int startDaysBefore;

  double get deposit => (price * percent / 100).roundToDouble();
  double get balance => ((price - deposit) * 100).round() / 100;
  DateTime get startDay => _addDays(collectionDay, -startDaysBefore);
  DateTime get reminderDay => _addDays(collectionDay, -CleerRules.depositReminderDaysBefore);

  /// The most days before collection this seller may start.
  static int maxStartDays({int? trustScore}) =>
      (trustScore ?? 0) >= CleerRules.depositEarlyStartTrustMin ? CleerRules.depositStartDaysMaxExcellent : CleerRules.depositStartDaysMax;

  /// Why this plan can't be sent, or null. [today] is the Lagos day.
  DepositPlanProblem? problem({required DateTime today, int? trustScore}) {
    if (!(price > 0)) return DepositPlanProblem.price;
    if (percent < CleerRules.depositPercentMin || percent > CleerRules.depositPercentMax) return DepositPlanProblem.percent;
    if (!collectionDay.isAfter(today)) return DepositPlanProblem.collectionDay;
    if (startDaysBefore < 1 || startDaysBefore > maxStartDays(trustScore: trustScore)) return DepositPlanProblem.startDays;
    if (!startDay.isAfter(today)) return DepositPlanProblem.tooLate;
    if (deposit <= 0 || balance <= 0) return DepositPlanProblem.percent;
    return null;
  }

  /// The day choices that still leave the start after today.
  List<int> startDayChoices({required DateTime today, int? trustScore}) => [
        for (final d in CleerRules.depositStartDayChoices)
          if (d <= maxStartDays(trustScore: trustScore) && _addDays(collectionDay, -d).isAfter(today)) d,
      ];

  /// The customer cancels on [today], having paid [paid] (the deposit alone, or the whole price).
  CancelOutcome cancelOutcome({required DateTime today, required double paid}) {
    final started = !today.isBefore(startDay);
    final keeps = started ? (paid < deposit ? paid : deposit) : 0.0;
    return CancelOutcome(
      backToBuyer: ((paid - keeps) * 100).round() / 100,
      sellerKeeps: keeps,
      notOwed: ((price - paid) * 100).round() / 100,
      started: started,
    );
  }

  /// Before the start day: everything back. From the start day: the seller keeps the deposit.
  List<CancelTier> get cancelTiers => [
        CancelTier(until: startDay, sellerKeeps: 0),
        CancelTier(from: startDay, sellerKeeps: deposit),
      ];

  /// The two stages the deal is made of: the deposit, due on the start day, then the balance at collection.
  List<({double amount, DateTime day, StageTrigger trigger})> get stages => [
        (amount: deposit, day: startDay, trigger: StageTrigger.onStart),
        (amount: balance, day: collectionDay, trigger: StageTrigger.onApproval),
      ];

  /// What is kept on the deal (Agreement.orderTerms) so both sides see the same terms.
  Map<String, dynamic> toTerms(OrderKind kind, {String? collectionTime}) => {
        'kind': 'DEPOSIT',
        'order': kind.name,
        'percent': percent,
        'deposit': deposit,
        'startDate': dayId(startDay),
        'collectionDate': dayId(collectionDay),
        if (collectionTime != null) 'collectionTime': collectionTime,
      };

  /// The plan stored on a deal of [price], or null when the deal has none.
  static DepositPlan? fromTerms(Map<String, dynamic>? terms, double price) {
    if (terms == null || terms['kind'] != 'DEPOSIT') return null;
    final collection = parseDayId(terms['collectionDate']), start = parseDayId(terms['startDate']);
    final percent = (terms['percent'] as num?)?.toInt();
    if (collection == null || start == null || percent == null) return null;
    return DepositPlan(price: price, percent: percent, collectionDay: collection, startDaysBefore: collection.difference(start).inDays);
  }
}

enum DepositPlanProblem { price, percent, collectionDay, startDays, tooLate }

/// A party or event paid in three dated parts.
class EventPlan {
  EventPlan({required this.total, required this.eventDay, required this.paidDay, List<int>? percents})
      : percents = percents ?? CleerRules.eventPartPercents;

  final double total;
  final DateTime eventDay;

  /// The day the customer paid the first part (or today, before they have).
  final DateTime paidDay;
  final List<int> percents;

  List<double> get amounts => splitByPercents(total, percents);
  double get deposit => amounts.first;
  double get shopping => amounts.length > 1 ? amounts[1] : 0;

  DateTime get depositReleaseDay => _addDays(paidDay, CleerRules.eventDepositHoldDays);
  DateTime get shoppingDueDay => _addDays(eventDay, -CleerRules.eventShoppingDueDaysBefore);
  DateTime get shoppingReleaseDay => _addDays(eventDay, -CleerRules.eventShoppingReleaseDaysBefore);
  DateTime get balanceDueDay => _addDays(eventDay, -CleerRules.eventBalanceDueDaysBefore);

  /// Each part: amount, the day it is due, the day it becomes the seller's (null: when the customer confirms).
  List<({double amount, DateTime due, DateTime? release, StageTrigger trigger})> get parts => [
        (amount: deposit, due: paidDay, release: depositReleaseDay, trigger: StageTrigger.onDate),
        (amount: shopping, due: shoppingDueDay, release: shoppingReleaseDay, trigger: StageTrigger.onDate),
        (amount: amounts.last, due: balanceDueDay, release: null, trigger: StageTrigger.onApproval),
      ];

  double get earlyCancelKeep => (deposit * CleerRules.eventEarlyCancelKeepPercent / 100).roundToDouble();

  /// Before the deposit is released: all back but a small share for the seller's time. Until shopping is due: the
  /// deposit. From then: the deposit and the shopping money.
  List<CancelTier> get cancelTiers => [
        CancelTier(until: depositReleaseDay, sellerKeeps: earlyCancelKeep),
        CancelTier(from: depositReleaseDay, until: shoppingDueDay, sellerKeeps: deposit),
        CancelTier(from: shoppingDueDay, sellerKeeps: deposit + shopping),
      ];

  CancelOutcome cancelOutcome({required DateTime today, required double paid}) {
    final tier = cancelTiers.lastWhere((t) => t.from == null || !today.isBefore(t.from!));
    final keeps = paid < tier.sellerKeeps ? paid : tier.sellerKeeps;
    return CancelOutcome(
      backToBuyer: ((paid - keeps) * 100).round() / 100,
      sellerKeeps: keeps,
      notOwed: ((total - paid) * 100).round() / 100,
      started: tier.from != null,
    );
  }

  /// A plan is only possible when every date is still ahead and in order.
  bool possible({required DateTime today}) => paidDay.isBefore(shoppingDueDay) && depositReleaseDay.isBefore(shoppingDueDay) && !paidDay.isBefore(today);
}

/// One stage of a quoted job, as the seller sets it.
class StageDraft {
  const StageDraft({required this.name, required this.amount, required this.trigger, required this.day});
  final String name;
  final double amount;
  final StageTrigger trigger;

  /// The day it is due: the start day, the day the customer is asked to approve, or the release date.
  final DateTime day;

  StageDraft copyWith({String? name, double? amount, StageTrigger? trigger, DateTime? day}) =>
      StageDraft(name: name ?? this.name, amount: amount ?? this.amount, trigger: trigger ?? this.trigger, day: day ?? this.day);
}

/// Why a staged job can't be sent, or null.
StagedJobProblem? stagedJobProblem({required double total, required List<StageDraft> stages, required DateTime today}) {
  if (!(total > 0)) return StagedJobProblem.total;
  if (stages.isEmpty || stages.length > 20) return StagedJobProblem.stages;
  if (stages.any((s) => s.name.trim().isEmpty || !(s.amount > 0))) return StagedJobProblem.stages;
  if (stages.any((s) => s.day.isBefore(today))) return StagedJobProblem.dates;
  final sum = stages.fold<double>(0, (t, s) => t + s.amount);
  if ((sum - total).abs() > 0.009) return StagedJobProblem.sum;
  return null;
}

enum StagedJobProblem { total, stages, dates, sum }

/// What is kept on a staged deal (Agreement.orderTerms).
Map<String, dynamic> stagedTerms({
  OrderKind? kind,
  required List<StageDraft> stages,
  double? materials,
  double? labour,
  Map<String, String>? measurements,
  String? style,
  DateTime? readyDay,
  DateTime? eventDay,
}) =>
    {
      'kind': 'STAGED',
      if (kind != null) 'order': kind.name,
      'stages': [for (final s in stages) {'trigger': s.trigger.id}],
      if (materials != null) 'materials': materials,
      if (labour != null) 'labour': labour,
      if (measurements != null && measurements.isNotEmpty) 'measurements': measurements,
      if (style != null && style.trim().isNotEmpty) 'style': style.trim(),
      if (readyDay != null) 'readyDate': dayId(readyDay),
      if (eventDay != null) 'eventDate': dayId(eventDay),
    };

/// The triggers stored for each stage of a staged deal; stages without one are released when the customer approves.
List<StageTrigger> stageTriggersOf(Map<String, dynamic>? terms, int count) {
  final list = terms?['stages'] is List ? terms!['stages'] as List : const [];
  return [for (var i = 0; i < count; i++) StageTrigger.fromId(i < list.length && list[i] is Map ? (list[i] as Map)['trigger'] : null)];
}
