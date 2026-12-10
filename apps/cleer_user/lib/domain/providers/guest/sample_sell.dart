import 'package:cleer/domain/providers/bring/bring_provider.dart';
import 'package:cleer/domain/providers/payment_link/pay_code_provider.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/domain/providers/seller_cash/seller_cash_provider.dart';
import 'package:cleer_core/cleer_core.dart';

/// Sample records for the seller journey (design page 4) in "Look around" (guest) mode. Nothing here is real.
abstract final class SampleSell {
  static final _now = DateTime.now();

  static const _seller = LinkSeller(name: 'Tunde A.', verified: true, business: 'Tunde’s Gadgets', trust: 82, completed: 12, rating: 4.8, ratings: 9, since: '2025');

  static final links = <PaymentLink>[
    PaymentLink(
      id: 'pl1', title: 'Wireless headphones', slug: 'headphones', handle: 'tunde', amount: 45000, views: 214, paidCount: 7,
      payCode: 'HEAD45', guardState: PayCodeState.live, seller: _seller, deliveryEnabled: true,
      proofAt: _now.subtract(const Duration(days: 3)),
    ),
    PaymentLink(
      id: 'pl2', title: 'iPhone 12, 128 GB', slug: 'iphone12', handle: 'tunde', amount: 385000, views: 31,
      payCode: 'IPHO12', guardState: PayCodeState.review, seller: _seller,
      proofAt: _now.subtract(const Duration(minutes: 12)),
    ),
    const PaymentLink(id: 'pl3', title: 'Phone repairs', slug: 'repairs', handle: 'tunde', views: 58, paidCount: 3),
  ];

  static PaymentLink? publicLink(String handle, String slug) => links.where((l) => l.handle == handle && l.slug == slug).firstOrNull ?? links.first;

  static PaymentLink? byPayCode(String code) => links.where((l) => l.payCode == code).firstOrNull;

  /// The code a seller writes beside the item in the live photo.
  static const proofCode = 'K7P2';

  static PayCodeStatus payCodeStatus(String linkId) {
    final l = links.where((l) => l.id == linkId).firstOrNull ?? links.first;
    final guard = payCodeGuard(trust: 82, completed: 12, idVerified: true, hasPayoutAccount: true, payoutInOwnName: true, amount: l.amount, title: l.title);
    return PayCodeStatus(
      linkId: l.id,
      title: l.title,
      amount: l.amount,
      payCode: l.payCode ?? 'REPA20',
      state: l.guardState,
      guard: guard,
      reasons: l.guardState == PayCodeState.review ? const ['OVER_PHOTO_PRICE', 'HIGH_RISK_ITEM', 'LIVE_PHOTO'] : const [],
      proofAt: l.proofAt,
      payoutName: 'TUNDE ADEYEMI',
      bankName: 'Zenith Bank',
      copyAlerts: l.id == 'pl1' ? [CopyAlert(linkId: 'copy1', photos: 3, at: _now.subtract(const Duration(hours: 5)))] : const [],
      sales: l.id == 'pl1'
          ? LinkSales(orders: 7, received: 270000, held: 45000, byChannel: const [
              ChannelSales(channel: LinkChannel.video, orders: 3, amount: 135000),
              ChannelSales(channel: LinkChannel.picture, orders: 2, amount: 90000),
              ChannelSales(channel: LinkChannel.website, orders: 1, amount: 45000),
              ChannelSales(channel: LinkChannel.status, orders: 1, amount: 45000),
            ], waiting: [
              // PayBtn-8: a buyer who came from the video, paid for a rider today.
              WaitingOrder(id: 'a8', amount: 47000, deliveryFee: 2000, channel: LinkChannel.video, area: 'Ikeja', method: 'RIDER', buyerFirstName: 'Ngozi', paidAt: _now.subtract(const Duration(minutes: 40))),
            ])
          : const LinkSales(),
    );
  }

  static DateTime _day(int d) => DateTime(_now.year, _now.month, _now.day).add(Duration(days: d));

  /// Cash-4: money held for the sample seller, by day.
  static final moneyComing = MoneyComing(nextDaysTotal: 842500, nextDaysDeals: 5, items: [
    ComingItem(id: 'g1', code: '3HQ7P', title: 'Sofa set', amount: 180000, date: _day(0), kind: ComingKind.autoRelease),
    ComingItem(id: 'g2', code: '8MZ2D', title: 'iPhone 13', amount: 225000, date: _day(2), kind: ComingKind.afterConfirm),
    ComingItem(id: 'g3', code: '5TR4K', title: 'Cake for Amaka', amount: 22500, date: _day(2), kind: ComingKind.stage, stage: 'Deposit'),
    ComingItem(id: 'g4', code: '2LP9X', title: 'Logo design', amount: 20000, date: _day(4), kind: ComingKind.stage, stage: 'Stage 2'),
    ComingItem(id: 'g5', code: '9WE3B', title: 'Owambe catering', amount: 170000, date: _day(5), kind: ComingKind.stage, stage: 'Deposit'),
    ComingItem(id: 'g6', code: '4NB8C', title: 'Wireless headphones', amount: 225000, date: _day(4), kind: ComingKind.afterConfirm),
  ]..sort((a, b) => a.date!.compareTo(b.date!)));

  /// Cash-3: the sample seller qualifies (trust 91, Gold).
  static const earlyPayout = EarlyPayoutStatus(
    eligible: true, blockers: [], trust: 91, level: 'GOLD', cap: 1000000, dealTitle: 'iPhone 13', dealAmount: 450000, early: 225000, rest: 225000,
  );

  /// Edge-Payout-Failed: a bank refused the transfer once; Cleer tries again automatically.
  static final payoutFailure = PayoutFailure(
    failed: true, amount: 450000, reason: 'Account restricted', failedAt: _now.subtract(const Duration(minutes: 40)),
    nextTryAt: _now.add(const Duration(hours: 2)), code: '7KQ2M', bankName: 'Zenith Bank', last4: '7730', payoutName: 'TUNDE ADEYEMI',
  );

  /// Bring-1..4: the sample seller's shop, customers and the results of one round of messages.
  static const bringHandle = 'tunde';
  static final bringCustomers = <BringCustomer>[
    BringCustomer(id: 'c1', firstName: 'Amaka', orders: 3, lastAt: _now.subtract(const Duration(days: 9))),
    BringCustomer(id: 'c2', firstName: 'Tobi', orders: 1, lastAt: _now.subtract(const Duration(days: 34))),
    BringCustomer(id: 'c3', firstName: 'Ngozi', kind: BringCustomerKind.started, lastAt: _now.subtract(const Duration(days: 20))),
    BringCustomer(id: 'c4', firstName: 'Kemi', orders: 2, lastAt: _now.subtract(const Duration(days: 60)), toldAt: _now.subtract(const Duration(days: 2)), canTell: false),
  ];
  static final bringStatus = BringStatus(
    newBuyers: 7, milestone: 10, toward: 7, toNext: 3, feeFreeEarned: 7, told: 12, opened: 9, paid: 4,
    results: [
      BringResult(id: 'b1', firstName: 'Amaka', state: BringState.paid, amount: 22500, agreementId: 'guest-deal', newBuyer: true, sentAt: _now.subtract(const Duration(days: 3))),
      BringResult(id: 'b2', firstName: 'Tobi', state: BringState.paid, amount: 15000, agreementId: 'guest-deal', sentAt: _now.subtract(const Duration(days: 3))),
      BringResult(id: 'b3', firstName: 'Ngozi', state: BringState.opened, canNudge: true, sentAt: _now.subtract(const Duration(days: 2))),
      BringResult(id: 'b4', firstName: 'Kemi', state: BringState.sent, canNudge: true, sentAt: _now.subtract(const Duration(days: 2))),
    ],
  );
}
