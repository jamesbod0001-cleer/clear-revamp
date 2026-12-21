import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/service/service_provider.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/milestone/milestone_enums.dart';

/// Sample records for the service-provider screens (bookings, deposits, jobs in stages), shown only in preview.
/// Nothing here is real.
abstract final class SvcSamples {
  static DateTime get _now => DateTime.now();
  static DateTime _today(int hour, int minute) {
    final l = toLagos(_now);
    // A Lagos wall-clock time today, as a real instant.
    return DateTime.utc(l.year, l.month, l.day, hour, minute).subtract(const Duration(hours: 1));
  }

  static DateTime _day(int fromToday) => lagosDay(_now).add(Duration(days: fromToday));

  /// The sample shop on the poster and the booking page.
  static const storeName = 'Sunny Cuts', storeCity = 'Ikeja', storeHandle = 'sunnycuts';
  /// Svc-6: the customer's 4-digit service code in preview. A real one comes only from the server.
  static const serviceCode = '4821';
  static String get storeUrl => '${AppConfig.publicBaseUrl}/s/$storeHandle';

  /// What the sample seller says out loud.
  static const heardTrade = 'I be barber for Ikeja';
  static const heardPrice = (heard: 'Kids haircut, one thousand five hundred', title: 'Kids haircut', price: 1500.0);
  static const heardJob = (heard: 'Ngozi, dress, twenty-five thousand, ready Saturday', title: 'Dress', price: 25000.0);

  static const prices = [
    ServicePrice(id: 'p1', title: 'Low cut', price: 2000),
    ServicePrice(id: 'p2', title: 'Fade', price: 3000),
    ServicePrice(id: 'p3', title: 'Dye', price: 4500),
  ];

  /// A Lagos wall-clock time today, or tomorrow once today's has passed.
  static DateTime _slot(int hour, int minute) {
    final t = _today(hour, minute);
    return t.isAfter(_now) ? t : t.add(const Duration(days: 1));
  }

  /// Open appointment slots on the sample shop page: each style at a few times today.
  static List<StoreListing> appointments() => [
        for (final p in prices)
          for (final (h, m) in [(14, 0), (15, 30), (17, 0), (18, 30)])
            StoreListing(
                id: '${p.id}-$h$m',
                title: p.title,
                price: p.price,
                category: 'service_work',
                stock: 1,
                bookingStartsAt: _slot(h, m).toUtc().toIso8601String(),
              ),
      ];

  static List<DeskRow> desk() => [
        DeskRow(id: 'svc-b1', code: 'B1', at: _today(15, 30), kind: 'BOOKING', item: 'Fade', customer: 'Emeka', amount: 3000, paid: true, state: DeskState.confirmed, noShowMinutes: 30),
        DeskRow(id: 'svc-b2', code: 'B2', at: _today(17, 0), kind: 'BOOKING', item: 'Low cut', customer: 'Tobi', amount: 2000, paid: true, state: DeskState.reminded, noShowMinutes: 30),
        DeskRow(id: 'svc-b3', code: 'B3', at: _today(18, 30), kind: 'BOOKING', item: 'Fade', customer: 'Musa', amount: 3000, paid: false, state: DeskState.waiting),
        DeskRow(id: cakeId, code: '4KD9B', at: _day(2).add(const Duration(hours: 9)), kind: 'ORDER', item: '3-tier red velvet cake', customer: 'Amaka', amount: 45000, paid: true, state: DeskState.confirmed, deposit: 22500, terms: 'DEPOSIT'),
        DeskRow(id: dressId, code: '7TN2Q', at: _day(11).add(const Duration(hours: 9)), kind: 'ORDER', item: 'Ngozi’s dress', customer: 'Ngozi', amount: 25000, paid: true, state: DeskState.confirmed, terms: 'STAGED'),
      ];

  static ServiceMoney money() => ServiceMoney(
        madeToday: 11000,
        madeWeek: 64500,
        customersWeek: 23,
        days: const [9500, 12000, 11000, 0, 0, 0, 0],
        held: 3000,
        heldCount: 1,
        lastPayout: (amount: 8000, at: _today(18, 5), bankName: 'Opay', last4: '3321'),
      );

  static const cakeId = 'svc-cake';
  static const dressId = 'svc-dress';
  static const eventId = 'svc-owambe';
  static const quoteId = 'svc-paint';

  static const _amaka = User(id: 'svc-u1', identityId: 'svc-u1', phoneNumber: '+2348062210000', firstName: 'Amaka', lastName: 'Eze', flutterwaveCustomerId: '');
  static const _ngozi = User(id: 'svc-u2', identityId: 'svc-u2', phoneNumber: '+2348062210001', firstName: 'Ngozi', lastName: 'Eze', flutterwaveCustomerId: '');
  static const _adebayo = User(id: 'svc-u3', identityId: 'svc-u3', phoneNumber: '+2348062210002', firstName: 'Bola', lastName: 'Adebayo', flutterwaveCustomerId: '');

  static Agreement _deal(String id, String code, double amount, String description, User buyer, Map<String, dynamic> terms, {AgreementStatus status = AgreementStatus.funded}) => Agreement(
        id: id,
        shortCode: code,
        amount: amount,
        currency: 'NGN',
        disbursementType: DisbursementType.milestones,
        category: AgreementCategory.servicesWork,
        description: description,
        initiatorRole: InitiatorRole.recipient,
        status: status,
        initiator: SampleData.guestUser,
        recipient: SampleData.guestUser,
        sender: buyer,
        senderId: buyer.id,
        recipientId: SampleData.guestUser.id,
        senderName: '${buyer.firstName} ${buyer.lastName}',
        participants: [SampleData.guestUser.id, buyer.id],
        orderTerms: terms,
        createdAt: _now.subtract(const Duration(days: 2)),
      );

  static List<OrderDeal> deals() {
    final cakePlan = DepositPlan(price: 45000, percent: 50, collectionDay: _day(2), startDaysBefore: 2);
    final dressStages = splitByPercents(25000, CleerRules.tailorStagePercents);
    final event = EventPlan(total: 850000, eventDay: _day(18), paidDay: _day(-2));
    Milestone m(String id, int order, String name, double amount, DateTime day, MilestoneStatus status) =>
        Milestone(id: id, order: order, name: name, amount: amount, status: status, expectedReleaseDate: day);
    return [
      OrderDeal(
        _deal(cakeId, '4KD9B', 45000, '3-tier red velvet cake', _amaka, cakePlan.toTerms(OrderKind.cake, collectionTime: '10:00')),
        [
          m('svc-cake-1', 0, 'Deposit', cakePlan.deposit, cakePlan.startDay, MilestoneStatus.inProgress),
          m('svc-cake-2', 1, 'Balance', cakePlan.balance, cakePlan.collectionDay, MilestoneStatus.pending),
        ],
      ),
      OrderDeal(
        _deal(dressId, '7TN2Q', 25000, 'Ngozi’s dress', _ngozi, {
          'kind': 'STAGED',
          'order': 'asoEbi',
          'stages': [{'trigger': 'START'}, {'trigger': 'APPROVE'}, {'trigger': 'APPROVE'}],
          'measurements': {'Bust': '36', 'Waist': '30', 'Hip': '40', 'Length': '44'},
          'style': 'Off-shoulder mermaid gown',
          'readyDate': dayId(_day(11)),
        }),
        [
          m('svc-dress-1', 0, 'Start · buy materials', dressStages[0], _day(-1), MilestoneStatus.released),
          m('svc-dress-2', 1, 'Fitting', dressStages[1], _day(6), MilestoneStatus.inProgress),
          m('svc-dress-3', 2, 'Collect the dress', dressStages[2], _day(11), MilestoneStatus.pending),
        ],
      ),
      OrderDeal(
        _deal(eventId, '5PX2R', 850000, 'Food for 200 guests · 60th birthday, Ikeja GRA', _adebayo, {
          'kind': 'STAGED',
          'order': 'owambeFood',
          'stages': [{'trigger': 'DATE'}, {'trigger': 'DATE'}, {'trigger': 'APPROVE'}],
          'eventDate': dayId(event.eventDay),
        }),
        [
          for (final (i, p) in event.parts.indexed)
            m('svc-ev-$i', i, ['Deposit · books your date', 'Food shopping', 'Balance after the party'][i], p.amount, p.release ?? p.due,
                i == 0 ? MilestoneStatus.inProgress : MilestoneStatus.pending),
        ],
      ),
      OrderDeal(
        _deal(quoteId, '9QT4M', 300000, 'Paint 3-bedroom flat, two coats', _ngozi, {
          'kind': 'STAGED',
          'stages': [{'trigger': 'START'}, {'trigger': 'APPROVE'}, {'trigger': 'APPROVE'}],
          'materials': 140000,
          'labour': 160000,
        }, status: AgreementStatus.awaitingFunding),
        [
          m('svc-q-1', 0, 'Deposit for materials', 140000, _day(3), MilestoneStatus.pending),
          m('svc-q-2', 1, 'Walls finished', 100000, _day(10), MilestoneStatus.pending),
          m('svc-q-3', 2, 'Final touches', 60000, _day(14), MilestoneStatus.pending),
        ],
      ),
    ];
  }
}
