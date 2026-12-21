import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/domain/providers/milestone/milestone_provider.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/agreement/agreement_use_case.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider, storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:uuid/uuid.dart';

// ---------------- The seller's trade ----------------

/// The work a service seller does, picked from pictures or said out loud (Svc-1).
enum ServiceTrade { barber, hair, tailor, makeup, mechanic, other }

/// Picks a trade out of what the seller said, in English, Pidgin, Yorùbá, Hausa or Igbo. Null when none is clear.
ServiceTrade? tradeFromSpeech(String said) {
  final t = said.toLowerCase();
  const words = <ServiceTrade, List<String>>{
    ServiceTrade.barber: ['barb', 'haircut', 'hair cut', 'gerun', 'wanzam', 'onye ntutu', 'clipper'],
    ServiceTrade.hair: ['hair', 'braid', 'weav', 'wig', 'irun', 'kitso', 'salon', 'stylist'],
    ServiceTrade.tailor: ['tailor', 'sew', 'fashion design', 'aso', 'telo', 'dinki', 'dressmak'],
    ServiceTrade.makeup: ['make-up', 'makeup', 'make up', 'gele', 'mua', 'beauty', 'kwalliya'],
    ServiceTrade.mechanic: ['mechanic', 'mekanik', 'vulcaniz', 'car repair', 'panel beat', 'makaniki'],
  };
  for (final e in words.entries) {
    if (e.value.any(t.contains)) return e.key;
  }
  return null;
}

class ServiceTradeNotifier extends Notifier<ServiceTrade?> {
  static const _storage = FlutterSecureStorage();
  static const _key = 'service_trade';

  @override
  ServiceTrade? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    try {
      final saved = await _storage.read(key: _key);
      for (final t in ServiceTrade.values) {
        if (t.name == saved) state = t;
      }
    } catch (_) {
      // No device storage (tests, private browsing): the choice lasts for this session.
    }
  }

  Future<void> choose(ServiceTrade trade) async {
    state = trade;
    try {
      await _storage.write(key: _key, value: trade.name);
    } catch (_) {}
  }
}

final serviceTradeProvider = NotifierProvider<ServiceTradeNotifier, ServiceTrade?>(ServiceTradeNotifier.new);

// ---------------- Prices ----------------

/// One service on the seller's price list: a shop listing for service work with no fixed appointment time.
class ServicePrice {
  const ServicePrice({required this.id, required this.title, required this.price});
  final String id, title;
  final double price;
}

/// The seller's price list from their shop. Empty when they have no shop yet.
final servicePricesProvider = FutureProvider.autoDispose<List<ServicePrice>>((ref) async {
  if (ref.watch(guestModeProvider)) return SvcSamples.prices;
  final store = await ref.watch(myStorefrontProvider.future);
  return [
    for (final l in store?.listings ?? const <StoreListing>[])
      if (l.active && l.category == 'service_work' && l.bookingStartsAt == null) ServicePrice(id: l.id, title: l.title, price: l.price),
  ];
});

/// Adds a service and its price to the seller's shop.
Future<void> addServicePrice(WidgetRef ref, {required String title, required double price}) async {
  if (ref.read(guestModeProvider)) return;
  final r = await ref.read(storefrontRepositoryProvider).action('upsertListing', {
    'title': title,
    'price': price,
    'category': 'service_work',
    'deliveryMethods': const ['MEETUP'],
  });
  r.getOrThrow();
  ref.invalidate(myStorefrontProvider);
}

// ---------------- Bookings and orders ----------------

enum DeskState { waiting, confirmed, reminded, finished, done }

enum DeskWindow { today, week, upcoming }

/// One booking or made-to-order collection on the seller's desk.
class DeskRow {
  const DeskRow({
    required this.id,
    required this.code,
    required this.at,
    required this.kind,
    required this.item,
    required this.amount,
    required this.paid,
    required this.state,
    this.customer,
    this.deposit,
    this.terms,
    this.noShowMinutes,
  });
  final String id, code, kind, item;
  /// A booking the customer agreed no-show terms for: minutes after the start before it can be claimed. Null: none.
  final int? noShowMinutes;
  final DateTime at;
  final String? customer, terms;
  final double amount;
  final double? deposit;
  final bool paid;
  final DeskState state;

  bool get isBooking => kind == 'BOOKING';

  factory DeskRow.fromJson(Map<String, dynamic> j) => DeskRow(
        id: j['id'] as String,
        code: j['code'] as String? ?? '',
        at: DateTime.parse(j['at'] as String).toLocal(),
        kind: j['kind'] as String? ?? 'BOOKING',
        item: j['item'] as String? ?? '',
        customer: j['customer'] as String?,
        amount: (j['amount'] as num?)?.toDouble() ?? 0,
        paid: j['paid'] == true,
        state: switch (j['state']) {
          'CONFIRMED' => DeskState.confirmed,
          'REMINDED' => DeskState.reminded,
          'FINISHED' => DeskState.finished,
          'DONE' => DeskState.done,
          _ => DeskState.waiting,
        },
        deposit: (j['deposit'] as num?)?.toDouble(),
        terms: j['terms'] as String?,
        noShowMinutes: (j['noShowMinutes'] as num?)?.toInt(),
      );
}

/// The Lagos-time span a desk window covers: today, the rest of this week (Mon–Sun), or the next two months.
({DateTime from, DateTime to}) deskSpan(DeskWindow w, DateTime now) {
  final today = lagosDay(now).subtract(const Duration(hours: 1));
  return switch (w) {
    DeskWindow.today => (from: today, to: today.add(const Duration(days: 1))),
    DeskWindow.week => (from: today, to: today.add(Duration(days: 8 - toLagos(now).weekday))),
    DeskWindow.upcoming => (from: today, to: today.add(const Duration(days: 60))),
  };
}

final serviceDeskProvider = FutureProvider.autoDispose.family<List<DeskRow>, DeskWindow>((ref, window) async {
  // A customer can book, pay or cancel while the desk is open.
  rereadOnChange(ref);
  final span = deskSpan(window, DateTime.now());
  if (ref.watch(guestModeProvider)) {
    return [for (final r in SvcSamples.desk()) if (!r.at.isBefore(span.from) && r.at.isBefore(span.to)) r];
  }
  final userId = ref.watch(userProfileProvider.select((u) => u.value?.id));
  if (userId == null) return const [];
  final r = await runGrowth(ref.watch(growthRepositoryProvider), 'serviceDay', {
    'from': span.from.toUtc().toIso8601String(),
    'to': span.to.toUtc().toIso8601String(),
  });
  final rows = (r is Map ? r['rows'] : null) as List? ?? const [];
  return [for (final row in rows) if (row is Map) DeskRow.fromJson(Map<String, dynamic>.from(row))];
});

// ---------------- Money ----------------

class ServiceMoney {
  const ServiceMoney({
    required this.madeToday,
    required this.madeWeek,
    required this.customersWeek,
    required this.days,
    required this.held,
    required this.heldCount,
    this.lastPayout,
  });
  final double madeToday, madeWeek, held;
  final int customersWeek, heldCount;

  /// Money sent to the bank on each day of this week, Monday first.
  final List<double> days;
  final ({double amount, DateTime at, String? bankName, String? last4})? lastPayout;

  factory ServiceMoney.fromJson(Map<String, dynamic> j) {
    final last = j['lastPayout'] is Map ? Map<String, dynamic>.from(j['lastPayout'] as Map) : null;
    return ServiceMoney(
      madeToday: (j['madeToday'] as num?)?.toDouble() ?? 0,
      madeWeek: (j['madeWeek'] as num?)?.toDouble() ?? 0,
      customersWeek: (j['customersWeek'] as num?)?.toInt() ?? 0,
      days: [for (final d in (j['days'] as List? ?? const [])) (d as num).toDouble()],
      held: (j['held'] as num?)?.toDouble() ?? 0,
      heldCount: (j['heldCount'] as num?)?.toInt() ?? 0,
      lastPayout: last == null || DateTime.tryParse('${last['at']}') == null
          ? null
          : (
              amount: (last['amount'] as num?)?.toDouble() ?? 0,
              at: DateTime.parse('${last['at']}').toLocal(),
              bankName: last['bankName'] as String?,
              last4: last['last4'] as String?,
            ),
    );
  }
}

final serviceMoneyProvider = FutureProvider.autoDispose<ServiceMoney>((ref) async {
  rereadOnChange(ref);
  if (ref.watch(guestModeProvider)) return SvcSamples.money();
  final userId = ref.watch(userProfileProvider.select((u) => u.value?.id));
  if (userId == null) return const ServiceMoney(madeToday: 0, madeWeek: 0, customersWeek: 0, days: [], held: 0, heldCount: 0);
  final r = await runGrowth(ref.watch(growthRepositoryProvider), 'serviceMoney');
  return ServiceMoney.fromJson(Map<String, dynamic>.from(r as Map));
});

// ---------------- Deposit orders and jobs in stages ----------------

/// A deal with its stages, for the deposit and staged-job screens.
class OrderDeal {
  const OrderDeal(this.agreement, this.milestones);
  final Agreement agreement;
  final List<Milestone> milestones;

  Map<String, dynamic>? get terms => agreement.orderTerms;
  OrderKind? get kind => OrderKindRules.fromId(terms?['order']);
  DepositPlan? get deposit => DepositPlan.fromTerms(terms, agreement.amount);
  bool get staged => terms?['kind'] == 'STAGED';
  List<StageTrigger> get triggers => stageTriggersOf(terms, milestones.length);
  DateTime? get readyDay => parseDayId(terms?['readyDate']);
  DateTime? get eventDay => parseDayId(terms?['eventDate']);
  Map<String, String> get measurements =>
      terms?['measurements'] is Map ? {for (final e in (terms!['measurements'] as Map).entries) '${e.key}': '${e.value}'} : const {};
  String? get style => terms?['style'] as String?;
  double? get materials => (terms?['materials'] as num?)?.toDouble();
  double? get labour => (terms?['labour'] as num?)?.toDouble();

  /// The customer's first name, as the seller may see it.
  String get customer => (agreement.senderName ?? agreement.sender?.firstName ?? '').split(' ').first;
}

final orderDealProvider = FutureProvider.autoDispose.family<OrderDeal, String>((ref, id) async {
  if (ref.watch(guestModeProvider)) return SvcSamples.deals().firstWhere((d) => d.agreement.id == id);
  final agreement = await ref.watch(agreementDetailsProvider(id).future);
  final milestones = await ref.watch(agreementMilestonesProvider(id).future);
  return OrderDeal(agreement, milestones);
});

/// Dep-7: where a deposit order the customer hasn't collected stands (messages sent, an answer, when it may close).
/// Times are epoch milliseconds from the server; in preview, a sample afternoon.
final depositNoShowProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) async {
  rereadOnChange(ref, agreementId: id);
  if (ref.watch(guestModeProvider)) {
    final today = DateTime.now();
    final at = (int h, int m) => DateTime(today.year, today.month, today.day, h, m).millisecondsSinceEpoch;
    return {'late': true, 'nudges': [DateTime.fromMillisecondsSinceEpoch(at(12, 5)).toUtc().toIso8601String(), '', ''], 'replied': false,
      'closeAt': at(18, 0), 'canClose': false, 'depositPaidOut': true};
  }
  return Map<String, dynamic>.from(await runGrowth(ref.watch(growthRepositoryProvider), 'depositNoShow', {'agreementId': id}) as Map);
});

/// The sample deal shown in preview for a kind of order.
String sampleDealFor(OrderKind? kind) => switch (kind) {
      OrderKind.owambeFood => SvcSamples.eventId,
      OrderKind.asoEbi => SvcSamples.dressId,
      null => SvcSamples.quoteId,
      _ => SvcSamples.cakeId,
    };

/// One stage to create: its name, amount and the day it falls due.
typedef NewStage = ({String name, double amount, DateTime day});

/// Creates a seller's payment request in stages, with the terms the server checks against the stages.
/// Returns the new deal, or throws the server's refusal.
Future<Agreement> createOrderDeal(
  WidgetRef ref, {
  required String description,
  required double total,
  required List<NewStage> stages,
  required Map<String, dynamic> terms,
  String phone = '',
}) async {
  final payouts = await ref.read(userPayoutDestinationsProvider.future);
  if (payouts.isEmpty) throw const NoPayoutAccount();
  final form = CreateAgreementFormData(
    initiatorRole: InitiatorRole.recipient,
    amount: total.toStringAsFixed(2),
    payoutDestination: payouts.first,
    disbursementType: DisbursementType.milestones,
    category: AgreementCategory.servicesWork,
    description: description,
    invitedPhone: phone,
    serviceLocation: ServiceLocation.remotely,
    milestones: [
      for (final s in stages) MilestoneDraft(id: const Uuid().v4(), name: s.name, amount: s.amount, releaseDate: s.day),
    ],
  );
  final result = await ref.read(agreementUseCaseProvider.notifier).initiateAgreement(form, orderTerms: terms);
  ref.invalidate(userOngoingAgreementsProvider);
  return result.getOrThrow();
}

/// The seller has no bank account to be paid into yet.
class NoPayoutAccount implements Exception {
  const NoPayoutAccount();
}

// ---------------- Help ----------------

/// Asks Cleer to call the seller back, or to help set up their prices. A person picks it up in support.
Future<void> requestServiceHelp(WidgetRef ref, {required bool setUp}) async {
  if (ref.read(guestModeProvider)) return;
  await runGrowth(ref.read(growthRepositoryProvider), 'serviceHelpRequest', {'topic': setUp ? 'SET_UP' : 'CALL_ME'});
}

// ---------------- A job by voice note ----------------

/// A job picked out of a voice note, for the seller to check before anything is sent.
typedef SvcJobDraft = ({String? name, String job, double? price, DateTime? day, String phone});

const _weekdays = {
  'monday': DateTime.monday, 'tuesday': DateTime.tuesday, 'wednesday': DateTime.wednesday, 'thursday': DateTime.thursday,
  'friday': DateTime.friday, 'saturday': DateTime.saturday, 'sunday': DateTime.sunday,
};

/// Reads "Ngozi, dress, twenty-five thousand, ready Saturday": the customer's first name when the note starts with
/// one, the job (the server's [title], or the next part said), the [price] the server heard, and the ready day
/// (a weekday is its next one after [today]; "tomorrow" is the day after). Nothing is guessed beyond what was said.
SvcJobDraft jobFromSpeech(String heard, {String? title, double? price, required DateTime today}) {
  final parts = [for (final p in heard.split(RegExp(r'[,.;]'))) if (p.trim().isNotEmpty) p.trim()];
  final first = parts.isEmpty ? '' : parts.first;
  final words = first.split(RegExp(r'\s+'));
  final isName = parts.length > 1 &&
      words.length <= 2 &&
      words.every((w) => RegExp(r'^[A-Z][a-zA-Z’\x27-]+$').hasMatch(w)) &&
      (title == null || first.toLowerCase() != title.toLowerCase());
  DateTime? day;
  final lower = heard.toLowerCase();
  if (RegExp(r'\btomorrow\b').hasMatch(lower)) day = today.add(const Duration(days: 1));
  for (final e in _weekdays.entries) {
    if (day == null && RegExp('\\b${e.key}\\b').hasMatch(lower)) {
      var ahead = (e.value - today.weekday) % 7;
      if (ahead == 0) ahead = 7;
      day = today.add(Duration(days: ahead));
    }
  }
  final rest = parts.skip(isName ? 1 : 0).where((p) => !RegExp(r'\b(ready|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday|thousand|hundred|naira|\d)', caseSensitive: false).hasMatch(p));
  final job = (title?.trim().isNotEmpty == true ? title!.trim() : rest.isEmpty ? '' : rest.first);
  return (name: isName ? first : null, job: job, price: price, day: day, phone: '');
}
