import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'dart:async';

import 'package:amplify_flutter/amplify_flutter.dart' hide XFile;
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
  return r is Box ? r.v : r;
}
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
  const RiderPayment({required this.id, required this.amount, required this.status});
  final String id;
  final double amount;
  final String status;
  bool get awaitingRider => status == 'AWAITING_RECIPIENT';
  bool get awaitingFunding => status == 'AWAITING_FUNDING';
  static RiderPayment? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], amount = json['amount'], status = json['status'];
    if (id is! String || amount is! num || status is! String) return null;
    return RiderPayment(id: id, amount: amount.toDouble(), status: status);
  }
}

class DeliveryState {
  const DeliveryState({this.shipment, this.events = const [], this.riderPayment, this.canExtendInspection = false});
  final Shipment? shipment;
  final List<DeliveryEvent> events;
  final RiderPayment? riderPayment;
  final bool canExtendInspection;
  DeliveryState copyWith({Shipment? shipment, List<DeliveryEvent>? events}) => DeliveryState(shipment: shipment ?? this.shipment, events: events ?? this.events, riderPayment: riderPayment, canExtendInspection: canExtendInspection);
}

@riverpod
class AgreementDelivery extends _$AgreementDelivery {
  LiveRefreshController? _refresh;
  @override
  Future<DeliveryState> build(String agreementId) async {
    if (ref.watch(guestModeProvider)) return DeliveryState(shipment: SampleData.shipment(agreementId), events: SampleData.deliveryEvents);
    final repo = ref.watch(deliveryRepositoryProvider);
    final initial = await _load(agreementId);
    if (!ref.mounted) return initial;
    final refresh = _refresh = attachLiveRefresh(ref, () async {
      final value = await _load(agreementId);
      if (ref.mounted) state = AsyncData(value);
    }, agreementId: agreementId, onError: (e, st) { if (ref.mounted) state = AsyncError(e, st); });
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
      canExtendInspection: m['canExtendInspection'] == true);
  }
  Future<Map<String, dynamic>> run(String action, [Map<String, dynamic> payload = const {}]) async {
    final out = (await ref.read(deliveryRepositoryProvider).action(agreementId, action, payload)).getOrThrow();
    if (ref.mounted) await _refresh?.request();
    return out;
  }
}

// ---------------- Disputes ----------------
class DisputeView {
  const DisputeView({this.dispute, this.evidence = const [], this.messages = const []});
  final DisputeCase? dispute;
  final List<DisputeEvidenceItem> evidence;
  final List<DisputeMessageItem> messages;
}

@riverpod
class AgreementDisputeCase extends _$AgreementDisputeCase {
  LiveRefreshController? _refresh;
  @override
  Future<DisputeView> build(String agreementId) async {
    final initial = await _load();
    if (!ref.mounted || ref.read(guestModeProvider)) return initial;
    _refresh = attachLiveRefresh(ref, () async {
      final value = await _load();
      if (ref.mounted) state = AsyncData(value);
    }, agreementId: agreementId, onError: (e, st) { if (ref.mounted) state = AsyncError(e, st); });
    return initial;
  }
  Future<DisputeView> _load() async {
    final repo = ref.read(disputeCaseRepositoryProvider);
    final d = (await repo.activeForAgreement(agreementId)).getOrThrow().v;
    if (d == null) return const DisputeView();
    final ev = (await repo.evidence(d.id)).getOrThrow();
    final msgs = (await repo.messages(d.id)).getOrThrow();
    return DisputeView(dispute: d, evidence: ev, messages: msgs);
  }
  Future<void> run(String action, Map<String, dynamic> payload) async {
    final id = action == 'open' ? 'new' : state.value!.dispute!.id;
    (await ref.read(disputeCaseRepositoryProvider).action(id, action, action == 'open' ? {...payload, 'agreementId': agreementId} : payload)).getOrThrow();
    if (ref.mounted) await _refresh?.request();
  }
}

// ---------------- Storefront ----------------
@riverpod
Future<StorefrontEligibility> storefrontEligibility(Ref ref) async => ref.watch(guestModeProvider) ? SampleData.eligibility : (await ref.watch(storefrontRepositoryProvider).eligibility()).getOrThrow();

@riverpod
Future<Storefront?> myStorefront(Ref ref) async {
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
    }, agreementId: agreementId, onError: (e, st) { if (ref.mounted) state = AsyncError(e, st); });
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
