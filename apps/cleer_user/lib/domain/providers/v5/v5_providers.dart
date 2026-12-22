import 'package:cleer/domain/providers/guest/sample_buy.dart';
import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'dart:async';

import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/use_cases/storage/storage_use_case.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cross_file/cross_file.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'v5_providers.g.dart';

// Add to packages/cleer_api/lib/cleer_api.dart:
//   export 'src/repositories/api/v5/amplify_v5_repositories_impl.dart' show kycRepositoryProvider, deliveryRepositoryProvider, disputeCaseRepositoryProvider, storefrontRepositoryProvider, chatRepositoryProvider;

/// Human message from a DataFailure (server sends "CODE|message"; the client puts message in DataFailure.message).
String failureText(Object e) {
  String? message;
  try { message = (e as dynamic).message as String?; } catch (_) {}
  return userErrorText(e, message: message);
}
String? failureCode(Object e) { try { return (e as dynamic).code as String?; } catch (_) { return null; } }

/// Unwraps growthAction / publicLookup results (JSON null arrives as Box(null)).
Future<dynamic> runGrowth(GrowthRepository repo, String action, [Map<String, dynamic> payload = const {}]) async {
  final r = (await repo.action(action, payload)).getOrThrow();
  final out = r is Box ? r.v : r;
  // This device just changed a deal: every open screen about it, and the lists it sits in, read again now instead
  // of waiting for the server's push (which can be late or missed on a weak connection).
  if (dealChangingActions.contains(action)) {
    final id = payload['agreementId'] ?? (out is Map ? out['agreementId'] ?? out['id'] : null);
    dealTouched(id is String ? id : '');
  }
  return out;
}

/// The server actions sent through [runGrowth] that change a deal. Reads are never listed: a read that announced a
/// change would make the screens that react to changes read again without end.
const dealChangingActions = <String>{
  'acceptAsSeller', 'acceptBuyerInvitation', 'declineInvitation',
  'cancelNow', 'cancelRequest', 'cancelRespond', 'cancelWithdraw', 'cancelNoDelivery',
  'proposePrice', 'answerPriceProposal', 'setAgreementOptions', 'regenerateLink', 'revokeLink',
  'createAgreementFromLink', 'wantedAcceptOffer', 'productRequestShop',
  'submitRating', 'closeNoShow', 'retryPayout', 'answerPayerName', 'sendReminder',
  'trustedCreate', 'trustedUpdate', 'trustedRevoke',
};
Future<dynamic> runPublic(GrowthRepository repo, String kind, Map<String, dynamic> params) async {
  final r = (await repo.publicLookup(kind, params)).getOrThrow();
  return r is Box ? r.v : r;
}

/// v1 — "Send reminder" on AwaitingResponseCard (rate-limited to 1 per 12h server-side). Returns the message.
Future<String> sendAgreementReminder(GrowthRepository repo, String agreementId) async =>
    (Map<String, dynamic>.from(await runGrowth(repo, 'sendReminder', {'agreementId': agreementId})))['message'] as String? ?? 'Reminder sent';

/// v1 — call from ActivityTimelineScreen on open so the bell badge clears.
Future<void> markActivitiesRead(GrowthRepository repo) => runGrowth(repo, 'markActivitiesRead');

/// Referral code captured from cleerpayments.com/r/:code, used once on the registration success screen.
class PendingReferralCode extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? c) => state = c;
}
final pendingReferralCodeProvider = NotifierProvider<PendingReferralCode, String?>(PendingReferralCode.new);

final paymentConfigurationProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async =>
    Map<String, dynamic>.from(await runPublic(ref.watch(growthRepositoryProvider), 'appConfig', {})));

final paymentEnvironmentProvider = FutureProvider.autoDispose<String>((ref) async {
  final config = await ref.watch(paymentConfigurationProvider.future);
  final mode = config['paymentEnvironment'];
  if (mode != 'live' && mode != 'sandbox') throw StateError('Payment configuration unavailable');
  return mode as String;
});

// ---------------- Limits ----------------
@riverpod
Future<AccountLimit> accountLimit(Ref ref) async {
  if (ref.watch(guestModeProvider)) return SampleData.accountLimit;
  ref.watch(userProfileProvider.select((u) => u.value?.id));
  ref.listen(liveChangesProvider, (_, next) {
    if (['RECONNECTED', 'User', 'IdentityVerification', 'BusinessVerification'].contains(next.value?['kind'])) ref.invalidateSelf();
  });
  return (await ref.watch(kycRepositoryProvider).getAccountLimit()).getOrThrow();
}

// ---------------- Proof uploads ----------------
/// Uploads to `<folder>/<identityId>/<scope>/<ts>.<ext>` (matches storage/resource.ts entity paths).
extension ProofUpload on WidgetRef {
  Future<String> uploadProof(XFile file, {required String folder, required String scope}) async {
    final user = read(userProfileProvider).value;
    if (user == null) throw DataFailure.notFound();
    final ext = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : 'jpg';
    final path = '$folder/${user.identityId}/$scope/${DateTime.now().millisecondsSinceEpoch}.$ext';
    final r = await read(storageUseCaseProvider.notifier).uploadFile(file: file, fullPath: path);
    return r.getOrThrow();
  }
}

// ---------------- Delivery ----------------
/// The separate escrow for a rider's fee. Only the person who ordered the rider receives it.
class RiderPayment {
  const RiderPayment({required this.id, required this.amount, required this.status, this.waitingForRiderBank = false, this.fromHeld = false});
  /// Paid from delivery money the buyer already paid on the deal: the seller has nothing to pay.
  final bool fromHeld;
  final String id;
  /// Delivered, but the rider hasn't added the bank their fee goes to yet (they do it after delivery).
  final bool waitingForRiderBank;
  final double amount;
  final String status;
  bool get awaitingRider => status == 'AWAITING_RECIPIENT';
  bool get awaitingFunding => status == 'AWAITING_FUNDING';
  bool get paid => status == 'FUNDED' || status == 'IN_PROGRESS';
  static RiderPayment? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], amount = json['amount'], status = json['status'];
    if (id is! String || amount is! num || status is! String) return null;
    return RiderPayment(id: id, amount: amount.toDouble(), status: status, waitingForRiderBank: json['waitingForRiderBank'] == true, fromHeld: json['fromHeld'] == true);
  }
}

/// An order's item list at the door: [units] of the same item, [itemTotal] for all of them (door-outcome.ts).
class PartOffer {
  const PartOffer({required this.units, required this.itemTotal, this.deliveryFee = 0});
  final int units;
  final double itemTotal;
  final double deliveryFee;
  /// What the buyer gets back for [missing] items: the same kobo-exact rounding as the server (rounded down).
  int get _itemKobo => (itemTotal * 100).round();
  double refundFor(int missing) => (_itemKobo * missing ~/ units) / 100;
  double sellerFor(int accepted) => (_itemKobo - _itemKobo * (units - accepted) ~/ units) / 100;
  static PartOffer? fromJson(Object? json) {
    if (json is! Map || json['units'] is! num || json['itemTotal'] is! num) return null;
    return PartOffer(units: (json['units'] as num).toInt(), itemTotal: (json['itemTotal'] as num).toDouble(), deliveryFee: (json['deliveryFee'] as num?)?.toDouble() ?? 0);
  }
}

/// A part accept already made (door-outcome.ts doorView).
class PartSplit {
  const PartSplit({required this.accepted, required this.units, required this.sellerItems, required this.refund});
  final int accepted, units;
  final double sellerItems, refund;
  static PartSplit? fromJson(Object? json) {
    if (json is! Map || json['accepted'] is! num || json['units'] is! num) return null;
    return PartSplit(accepted: (json['accepted'] as num).toInt(), units: (json['units'] as num).toInt(),
        sellerItems: (json['sellerItems'] as num?)?.toDouble() ?? 0, refund: (json['refund'] as num?)?.toDouble() ?? 0);
  }
}

class DeliveryState {
  const DeliveryState({this.shipment, this.events = const [], this.riderPayment, this.canExtendInspection = false, this.topUp, this.paidDeliveryFee, this.actions, this.courierName, this.agreementStatus, this.sellerPayment, this.sellerPaymentUsed = false, this.sellerPaidTotal = 0, this.buyerAddress, this.deliveryArea, this.bookingPending = false, this.addressHeld, this.pickupCode, this.cancelRequested = false, this.releaseHeld = false, this.shopPickup, this.courierQuietAt, this.fundedAt, this.buyerPhoneChecked = false, this.partOffer, this.partSplit, this.refusalDeliveryFee = 0, this.riderVerified = false, this.deliveryWhen, this.riderCallBridge = false});
  /// When the buyer asked for it: `{asap: true}` or `{day: 'yyyy-MM-dd', slot: 'MORNING'…}`. Null when they did not say.
  final Map<String, dynamic>? deliveryWhen;
  /// The server can call the rider with both numbers hidden. Until then "Call through Cleer" stays hidden.
  final bool riderCallBridge;
  /// "What arrived?": the order's item list (2 or more of one item) the buyer can tick at the door. Null when the deal has none.
  final PartOffer? partOffer;
  /// A part accept already made: what the seller gets for the accepted items and what goes back to the buyer.
  final PartSplit? partSplit;
  /// What a refusal the buyer chose keeps out of their refund: the delivery fee paid with the item.
  final double refusalDeliveryFee;
  /// Cleer checked the rider's identity, so "verified" may be shown next to their name.
  final bool riderVerified;
  /// Seller only: when Cleer confirmed the buyer's payment (Agreement.fundedAt), for the "Paid & locked" card.
  final DateTime? fundedAt;
  /// Seller only: the phone on the buyer's address is one Cleer checked (a verified account or a guest's texted code).
  final bool buyerPhoneChecked;
  /// For shop staff only: the shop's own pickup address, filled in for a rider instead of one saved on their account.
  final String? shopPickup;
  /// A courier booked through Cleer stopped scanning the parcel: when it last moved. Null while it is moving.
  final DateTime? courierQuietAt;
  /// The deal's money is held for a check (a dispute, a report, a review): it is not on its way to the seller yet.
  final bool releaseHeld;
  /// A courier booking Cleer could not confirm is being checked by staff: nobody books or sets up anything meanwhile.
  final bool bookingPending;
  /// Whether Cleer holds the buyer's address (so the forms don't ask for it). Null when the server did not say.
  final bool? addressHeld;
  /// The seller's 4-digit pickup code for their rider, only ever given to the seller (or their shop staff) before pickup.
  final String? pickupCode;
  /// The seller already asked Cleer to cancel the courier booking.
  final bool cancelRequested;
  /// The buyer's address, given to the seller only once paid and only when the seller carries it themselves (by hand,
  /// or abroad with a carrier they book). Null otherwise: a Cleer-booked courier gets it from the server.
  final Map<String, dynamic>? buyerAddress;
  /// Where it is going as both sides may see it: a state, or city and country.
  final String? deliveryArea;
  /// The seller's own payment for courier cost above what the buyer paid. Cleer never books a courier on credit.
  final RiderPayment? sellerPayment;
  final bool sellerPaymentUsed;
  /// What the seller has paid towards a courier and not used yet.
  /// Everything the seller paid towards the courier and hasn't used yet (a second payment covers only a further rise).
  final double sellerPaidTotal;
  double get sellerPaidUnused => sellerPaymentUsed ? 0 : sellerPaidTotal > 0 ? sellerPaidTotal : (sellerPayment != null && sellerPayment!.paid ? sellerPayment!.amount : 0);
  /// The deal's status as the server saw it with these steps (for example DISPUTED).
  final String? agreementStatus;
  bool get disputed => agreementStatus == 'DISPUTED';
  /// The steps the server allows this person to take now. The screen draws its buttons from this and nothing else,
  /// so it never offers a step the server would refuse. Null when the server did not say: the screen is read-only.
  final Set<String>? actions;
  bool can(String action) => actions?.contains(action) ?? false;
  /// The courier's name for people ("Fez Delivery"), never an internal id.
  final String? courierName;
  /// What the buyer paid for a courier and is still held for one. Null when the server did not say.
  final double? paidDeliveryFee;
  /// An extra amount the seller asked the buyer to add for delivery after courier prices rose.
  final RiderPayment? topUp;
  final Shipment? shipment;
  final List<DeliveryEvent> events;
  final RiderPayment? riderPayment;
  final bool canExtendInspection;
  DeliveryState copyWith({Shipment? shipment, List<DeliveryEvent>? events}) => DeliveryState(shipment: shipment ?? this.shipment, events: events ?? this.events, riderPayment: riderPayment, canExtendInspection: canExtendInspection, topUp: topUp, paidDeliveryFee: paidDeliveryFee, actions: actions, courierName: courierName, agreementStatus: agreementStatus, sellerPayment: sellerPayment, sellerPaymentUsed: sellerPaymentUsed, sellerPaidTotal: sellerPaidTotal, buyerAddress: buyerAddress, deliveryArea: deliveryArea, bookingPending: bookingPending, addressHeld: addressHeld, pickupCode: pickupCode, cancelRequested: cancelRequested, releaseHeld: releaseHeld, shopPickup: shopPickup, courierQuietAt: courierQuietAt, fundedAt: fundedAt, buyerPhoneChecked: buyerPhoneChecked, partOffer: partOffer, partSplit: partSplit, refusalDeliveryFee: refusalDeliveryFee, riderVerified: riderVerified, deliveryWhen: deliveryWhen, riderCallBridge: riderCallBridge);
}

@riverpod
class AgreementDelivery extends _$AgreementDelivery {
  LiveRefreshController? _refresh;
  @override
  Future<DeliveryState> build(String agreementId) async {
    if (ref.watch(guestModeProvider)) return DeliveryState(shipment: SampleData.shipment(agreementId), events: SampleData.deliveryEvents, actions: SampleData.shipmentBuyerActions, courierName: 'GIG Logistics', courierQuietAt: SampleBuy.courierQuietAt(agreementId));
    final repo = ref.watch(deliveryRepositoryProvider);
    final initial = await _load(agreementId);
    if (!ref.mounted) return initial;
    final refresh = _refresh = attachLiveRefresh(ref, () async {
      final value = await _load(agreementId);
      if (ref.mounted) state = AsyncData(value);
    }, agreementId: agreementId, onError: (e, st) { if (ref.mounted && !state.hasValue) state = AsyncError(e, st); });
    final subscriptions = [
      repo.observeShipment(agreementId).listen((_) => refresh.notify(), onError: (_) => refresh.notify()),
      repo.observeEvents(agreementId).listen((_) => refresh.notify(), onError: (_) => refresh.notify()),
    ];
    ref.onDispose(() { for (final subscription in subscriptions) { subscription.cancel(); } });
    return initial;
  }
  Future<DeliveryState> _load(String id) async {
    final m = (await ref.read(deliveryRepositoryProvider).action(id, 'get')).getOrThrow();
    return DeliveryState(shipment: m['shipment'] == null ? null : Shipment.fromJson(Map<String, dynamic>.from(m['shipment'])),
      events: ((m['events'] as List?) ?? []).map((e) => DeliveryEvent.fromJson(Map<String, dynamic>.from(e))).toList()..sort((a, b) => a.occurredAt.compareTo(b.occurredAt)),
      riderPayment: RiderPayment.fromJson(m['riderPayment']),
      topUp: RiderPayment.fromJson(m['deliveryTopUp']),
      paidDeliveryFee: (m['paidDeliveryFee'] as num?)?.toDouble(),
      canExtendInspection: m['canExtendInspection'] == true,
      actions: m['actions'] is List ? {for (final a in m['actions'] as List) if (a is String) a} : null,
      courierName: m['courierName'] as String?,
      agreementStatus: m['agreementStatus'] as String?,
      sellerPayment: RiderPayment.fromJson(m['sellerPayment']),
      sellerPaymentUsed: (m['sellerPayment'] as Map?)?['used'] == true,
      sellerPaidTotal: ((m['sellerPayment'] as Map?)?['paidTotal'] as num?)?.toDouble() ?? 0,
      buyerAddress: m['buyerAddress'] is Map ? Map<String, dynamic>.from(m['buyerAddress'] as Map) : null,
      deliveryArea: m['deliveryArea'] as String?,
      bookingPending: m['bookingPending'] == true,
      addressHeld: m['addressHeld'] is bool ? m['addressHeld'] as bool : null,
      pickupCode: m['pickupCode'] as String?,
      cancelRequested: m['cancelRequested'] == true,
      releaseHeld: m['releaseHeld'] == true,
      shopPickup: m['shopPickup'] as String?,
      courierQuietAt: DateTime.tryParse(m['courierQuietAt'] as String? ?? '')?.toLocal(),
      fundedAt: DateTime.tryParse(m['fundedAt'] as String? ?? '')?.toLocal(),
      buyerPhoneChecked: m['buyerPhoneChecked'] == true,
      deliveryWhen: m['deliveryWhen'] is Map ? Map<String, dynamic>.from(m['deliveryWhen'] as Map) : null,
      riderCallBridge: m['riderCallBridge'] == true,
      partOffer: PartOffer.fromJson(m['partOffer']),
      partSplit: PartSplit.fromJson(m['partSplit']),
      refusalDeliveryFee: (m['refusalDeliveryFee'] as num?)?.toDouble() ?? 0,
      riderVerified: m['riderVerified'] == true);
  }
  Future<Map<String, dynamic>> run(String action, [Map<String, dynamic> payload = const {}]) async {
    final out = (await ref.read(deliveryRepositoryProvider).action(agreementId, action, payload)).getOrThrow();
    // The deal itself changes with most delivery steps (its stage, its timeline, the home lists): they re-read too.
    dealTouched(agreementId);
    if (ref.mounted) await _refresh?.request();
    return out;
  }
}

// ---------------- Disputes ----------------
class DisputeView {
  const DisputeView({this.dispute, this.evidence = const [], this.messages = const [], this.reviewerName});
  /// The staff member reviewing it as the parties may see them: "Funmi A." (server dispute-action 'reviewer'; the
  /// staff id and full name are never sent). Null while no one is assigned, or when it couldn't be read.
  final String? reviewerName;
  final DisputeCase? dispute;
  final List<DisputeEvidenceItem> evidence;
  final List<DisputeMessageItem> messages;
}

@riverpod
class AgreementDisputeCase extends _$AgreementDisputeCase {
  LiveRefreshController? _refresh;
  @override
  Future<DisputeView> build(String agreementId) async {
    // The preview has no server: its sample disputes come from the guest records.
    if (ref.read(guestModeProvider)) return DisputeView(dispute: SampleBuy.dispute(agreementId));
    final initial = await _load();
    if (!ref.mounted || ref.read(guestModeProvider)) return initial;
    _refresh = attachLiveRefresh(ref, () async {
      final value = await _load();
      if (ref.mounted) state = AsyncData(value);
    }, agreementId: agreementId, onError: (e, st) { if (ref.mounted && !state.hasValue) state = AsyncError(e, st); });
    return initial;
  }
  Future<DisputeView> _load() async {
    final repo = ref.read(disputeCaseRepositoryProvider);
    final d = (await repo.activeForAgreement(agreementId)).getOrThrow().v;
    if (d == null) return const DisputeView();
    final ev = (await repo.evidence(d.id)).getOrThrow();
    final msgs = (await repo.messages(d.id)).getOrThrow();
    // Best effort: the case still shows when this can't be read ("Waiting for a reviewer").
    final Map<String, dynamic>? who = d.isOpen ? (await repo.action(d.id, 'reviewer')).getOrNull() : null;
    final reviewer = who == null ? null : who['reviewerName'];
    return DisputeView(dispute: d, evidence: ev, messages: msgs, reviewerName: reviewer is String ? reviewer : null);
  }
  Future<Map<String, dynamic>> run(String action, Map<String, dynamic> payload) async {
    final id = action == 'open' ? 'new' : state.value!.dispute!.id;
    final result = (await ref.read(disputeCaseRepositoryProvider).action(id, action, action == 'open' ? {...payload, 'agreementId': agreementId} : payload)).getOrThrow();
    dealTouched(agreementId);
    if (ref.mounted) await _refresh?.request();
    return result;
  }
}

// ---------------- Storefront ----------------
@riverpod
Future<StorefrontEligibility> storefrontEligibility(Ref ref) async {
  // Shown on Home, which stays open: a shop becomes possible after the first completed deal or an ID check.
  rereadOnChange(ref);
  return ref.watch(guestModeProvider) ? SampleData.eligibility : (await ref.watch(storefrontRepositoryProvider).eligibility()).getOrThrow();
}

@riverpod
Future<Storefront?> myStorefront(Ref ref) async {
  // Stock, orders and a listing's review state change when buyers pay or the Cleer team checks a listing.
  rereadOnChange(ref);
  final uid = ref.watch(userProfileProvider.select((u) => u.value?.id));
  if (uid == null) return null;
  return (await ref.watch(storefrontRepositoryProvider).mine(uid)).getOrThrow().v;
}

@riverpod
Future<Storefront?> publicStorefront(Ref ref, String handle) async => (await ref.watch(storefrontRepositoryProvider).byHandle(handle)).getOrThrow().v;

// ---------------- Chat ----------------
@riverpod
class AgreementChat extends _$AgreementChat {
  LiveRefreshController? _refresh;
  @override
  Future<List<ChatMessage>> build(String agreementId) async {
    final repo = ref.watch(chatRepositoryProvider);
    final initial = (await repo.messages(agreementId)).getOrThrow();
    if (!ref.mounted || ref.read(guestModeProvider)) return initial;
    final refresh = _refresh = attachLiveRefresh(ref, () async {
      final messages = (await repo.messages(agreementId)).getOrThrow();
      if (ref.mounted) state = AsyncData(messages);
    }, agreementId: agreementId, onError: (e, st) { if (ref.mounted && !state.hasValue) state = AsyncError(e, st); });
    final sub = repo.observe(agreementId).listen((_) => refresh.notify(), onError: (_) => refresh.notify());
    ref.onDispose(sub.cancel);
    return initial;
  }
  Future<void> send({required List<String> participants, String? body, String? photoKey}) async {
    final uid = ref.read(userProfileProvider).value!.id;
    (await ref.read(chatRepositoryProvider).send(agreementId: agreementId, participants: participants, senderId: uid, body: body, photoKey: photoKey)).getOrThrow();
    if (ref.mounted) await _refresh?.request();
  }
}
