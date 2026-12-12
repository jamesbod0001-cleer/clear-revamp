import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_sell.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Pay codes (Pay via Cleer): a payment link's short code, QR and button, and the checks before they open.
/// Server: amplify/functions/shared/pay-code-actions.ts (growth-action) and public-lookup payCode / payCodeReport.

PayCodeBand payCodeBandFrom(String? raw) => switch (raw) {
      'NEW' => PayCodeBand.newAccount,
      'BUILDING' => PayCodeBand.building,
      'GOOD' => PayCodeBand.good,
      'EXCELLENT' => PayCodeBand.excellent,
      _ => PayCodeBand.atRisk,
    };

PayCodeGuard payCodeGuardFromJson(Map j) => PayCodeGuard(
      band: payCodeBandFrom(j['band'] as String?),
      maxPerBuyer: (j['maxPerBuyer'] as num?)?.toInt(),
      blockers: [for (final b in (j['blockers'] as List? ?? const [])) ?payCodeBlockerFrom('$b')],
      needsPhoto: j['needsPhoto'] == true,
      needsReview: j['needsReview'] == true,
      secondCheck: j['secondCheck'] == true,
    );

/// Another seller's code that used this seller's photos, which Cleer paused.
class CopyAlert {
  const CopyAlert({required this.linkId, required this.photos, required this.at});
  final String linkId;
  final int photos;
  final DateTime? at;
  factory CopyAlert.fromJson(Map j) => CopyAlert(linkId: '${j['linkId']}', photos: (j['photos'] as num?)?.toInt() ?? 0, at: DateTime.tryParse('${j['at']}'));
}

class ChannelSales {
  const ChannelSales({required this.channel, required this.orders, required this.amount});
  final LinkChannel channel;
  final int orders;
  final double amount;
}

/// PayBtn-8: an order from this link that is paid and held but not sent yet (server: shared/link-sales.ts waitingOrders).
/// The seller gets the buyer's first name and area only; the full address stays sealed for the rider.
class WaitingOrder {
  const WaitingOrder({required this.id, required this.amount, required this.channel, this.area, this.method, this.deliveryFee = 0, this.buyerFirstName, this.paidAt});
  final String id;
  final double amount, deliveryFee;
  final LinkChannel channel;
  final String? area, buyerFirstName;

  /// RIDER, COURIER, BUS, MEETUP or DIGITAL, as the buyer chose it; null when they didn't choose.
  final String? method;
  final DateTime? paidAt;

  factory WaitingOrder.fromJson(Map j) => WaitingOrder(
        id: '${j['id']}',
        amount: (j['amount'] as num?)?.toDouble() ?? 0,
        channel: linkChannelFrom('${j['channel']}') ?? LinkChannel.link,
        area: j['area'] as String?,
        method: j['deliveryMethod'] as String?,
        deliveryFee: (j['deliveryFee'] as num?)?.toDouble() ?? 0,
        buyerFirstName: j['buyerFirstName'] as String?,
        paidAt: DateTime.tryParse('${j['paidAt']}'),
      );
}

/// What one link has brought in (server: shared/link-sales.ts). [byChannel] is this month's; the totals are all-time.
class LinkSales {
  const LinkSales({this.orders = 0, this.received = 0, this.held = 0, this.byChannel = const [], this.waiting = const []});
  final int orders;
  final double received, held;
  final List<ChannelSales> byChannel;
  final List<WaitingOrder> waiting;
  factory LinkSales.fromJson(Map j) => LinkSales(
        orders: (j['orders'] as num?)?.toInt() ?? 0,
        received: (j['received'] as num?)?.toDouble() ?? 0,
        held: (j['held'] as num?)?.toDouble() ?? 0,
        byChannel: [
          for (final c in (j['byChannel'] as List? ?? const []))
            ChannelSales(channel: linkChannelFrom('${c['channel']}') ?? LinkChannel.link, orders: (c['orders'] as num?)?.toInt() ?? 0, amount: (c['amount'] as num?)?.toDouble() ?? 0),
        ],
        waiting: [for (final o in (j['waiting'] as List? ?? const [])) WaitingOrder.fromJson(Map.from(o as Map))],
      );
}

class PayCodeStatus {
  const PayCodeStatus({
    required this.linkId,
    required this.title,
    required this.amount,
    required this.payCode,
    required this.state,
    required this.guard,
    this.reasons = const [],
    this.proofPhoto,
    this.proofAt,
    this.photos = const [],
    this.copyAlerts = const [],
    this.payoutName,
    this.bankName,
    this.sales = const LinkSales(),
    this.reviewNote,
  });
  final String linkId, title;
  final double? amount;
  final String? payCode;
  final PayCodeState? state;
  final PayCodeGuard guard;
  final List<String> reasons;
  final String? proofPhoto;
  final DateTime? proofAt;
  final List<String> photos;
  final List<CopyAlert> copyAlerts;
  final String? payoutName, bankName, reviewNote;
  final LinkSales sales;

  bool get open => payCodeOpen(state);

  factory PayCodeStatus.fromJson(Map j) {
    final l = Map.from(j['link'] as Map);
    return PayCodeStatus(
      linkId: '${l['id']}',
      title: '${l['title']}',
      amount: (l['amount'] as num?)?.toDouble(),
      payCode: l['payCode'] as String?,
      state: payCodeStateFrom(l['guardState'] as String?),
      guard: payCodeGuardFromJson(Map.from(j['guard'] as Map? ?? const {})),
      reasons: [for (final r in (l['guardReasons'] as List? ?? const [])) '$r'],
      proofPhoto: l['proofPhoto'] as String?,
      proofAt: DateTime.tryParse('${l['proofAt']}'),
      photos: [for (final p in (l['photos'] as List? ?? const [])) '$p'],
      copyAlerts: [for (final a in (l['copyAlerts'] as List? ?? const [])) CopyAlert.fromJson(Map.from(a as Map))],
      payoutName: j['payoutName'] as String?,
      bankName: j['bankName'] as String?,
      sales: LinkSales.fromJson(Map.from(j['sales'] as Map? ?? const {})),
      reviewNote: l['reviewNote'] as String?,
    );
  }
}

final payCodeStatusProvider = FutureProvider.autoDispose.family<PayCodeStatus, String>((ref, linkId) async {
  // The Cleer team approves, pauses or rejects a pay code while the seller waits on this page.
  rereadOnChange(ref);
  if (ref.watch(guestModeProvider)) return SampleSell.payCodeStatus(linkId);
  return PayCodeStatus.fromJson(Map.from(await runGrowth(ref.watch(growthRepositoryProvider), 'payCodeStatus', {'linkId': linkId}) as Map));
});

/// The seller's pay code actions. In preview nothing is sent: each returns what the sample would show.
class PayCodeActions {
  PayCodeActions(this.ref);
  final Ref ref;
  bool get _guest => ref.read(guestModeProvider);
  GrowthRepository get _repo => ref.read(growthRepositoryProvider);

  Future<void> turnOn(String linkId) async {
    if (_guest) return;
    await runGrowth(_repo, 'turnOnPayCode', {'linkId': linkId});
    _refresh(linkId);
  }

  /// Today's code to write beside the item. Each photo gets a new one.
  Future<String> challenge(String linkId) async {
    if (_guest) return SampleSell.proofCode;
    return '${(await runGrowth(_repo, 'payCodeChallenge', {'linkId': linkId}) as Map)['code']}';
  }

  Future<void> submitProof(String linkId, String photoKey) async {
    if (_guest) return;
    await runGrowth(_repo, 'submitPayCodeProof', {'linkId': linkId, 'photo': photoKey});
    _refresh(linkId);
  }

  /// Registers product photos by their marks. True when they turned out to be another seller's.
  Future<bool> setPhotos(String linkId, List<({String key, String mark})> photos) async {
    if (_guest) return false;
    final r = await runGrowth(_repo, 'setPayCodePhotos', {
      'linkId': linkId,
      'photos': [for (final p in photos) {'key': p.key, 'mark': p.mark}],
    }) as Map;
    _refresh(linkId);
    return r['copied'] == true;
  }

  Future<void> watch(String linkId) async {
    if (_guest) return;
    await runGrowth(_repo, 'watchPayCode', {'linkId': linkId});
  }

  void _refresh(String linkId) {
    ref.invalidate(payCodeStatusProvider(linkId));
    ref.invalidate(userPaymentLinksProvider);
  }
}

final payCodeActionsProvider = Provider.autoDispose<PayCodeActions>(PayCodeActions.new);

/// A buyer typed a code (works signed out). Null when no code matches.
Future<PaymentLink?> lookupPayCode(WidgetRef ref, String code) async {
  final c = normalizePayCode(code);
  if (!validPayCode(c)) return null;
  if (ref.read(guestModeProvider)) return SampleSell.byPayCode(c);
  final j = await runPublic(ref.read(growthRepositoryProvider), 'payCode', {'code': c});
  return j == null ? null : PaymentLink.fromJson(j as Map);
}

/// "No, different name": reports the advert. Returns whether the code is now paused.
Future<bool> reportPayCode(WidgetRef ref, String linkId, String sawName) async {
  if (ref.read(guestModeProvider)) return false;
  final r = await runPublic(ref.read(growthRepositoryProvider), 'payCodeReport', {'linkId': linkId, 'sawName': sawName});
  return (r as Map)['paused'] == true;
}
