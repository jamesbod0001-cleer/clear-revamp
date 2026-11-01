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

/// Referral code captured from cleer.ng/r/:code, used once on the registration success screen.
class PendingReferralCode extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? c) => state = c;
}
final pendingReferralCodeProvider = NotifierProvider<PendingReferralCode, String?>(PendingReferralCode.new);

// ---------------- Limits ----------------
@riverpod
Future<AccountLimit> accountLimit(Ref ref) async {
  if (ref.watch(guestModeProvider)) return SampleData.accountLimit;
  ref.watch(userProfileProvider.select((u) => u.value?.id));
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
class DeliveryState {
  const DeliveryState({this.shipment, this.events = const []});
  final Shipment? shipment;
  final List<DeliveryEvent> events;
  DeliveryState copyWith({Shipment? shipment, List<DeliveryEvent>? events}) => DeliveryState(shipment: shipment ?? this.shipment, events: events ?? this.events);
}

@riverpod
class AgreementDelivery extends _$AgreementDelivery {
  final _subs = <StreamSubscription>[];
  final _log = AmplifyLogger('AgreementDelivery');

  @override
  Future<DeliveryState> build(String agreementId) async {
    if (ref.watch(guestModeProvider)) return DeliveryState(shipment: SampleData.shipment(agreementId), events: SampleData.deliveryEvents);
    final repo = ref.watch(deliveryRepositoryProvider);
    ref.onDispose(() { for (final s in _subs) { s.cancel(); } });
    _subs.add(repo.observeShipment(agreementId).listen((s) {
      final cur = state.value ?? const DeliveryState();
      if (cur.shipment == null || cur.shipment!.id == s.id || s.isActive) state = AsyncData(cur.copyWith(shipment: s));
    }, onError: (e) => _log.error('shipment stream', e)));
    _subs.add(repo.observeEvents(agreementId).listen((e) {
      final cur = state.value ?? const DeliveryState();
      if (cur.events.any((x) => x.id == e.id)) return;
      state = AsyncData(cur.copyWith(events: [...cur.events, e]..sort((a, b) => a.occurredAt.compareTo(b.occurredAt))));
    }, onError: (e) => _log.error('event stream', e)));
    return _load(agreementId);
  }

  Future<DeliveryState> _load(String id) async {
    final m = (await ref.read(deliveryRepositoryProvider).action(id, 'get')).getOrThrow();
    return DeliveryState(
      shipment: m['shipment'] == null ? null : Shipment.fromJson(Map<String, dynamic>.from(m['shipment'])),
      events: ((m['events'] as List?) ?? []).map((e) => DeliveryEvent.fromJson(Map<String, dynamic>.from(e))).toList(),
    );
  }

  /// Runs an action, then reloads so the screen always reflects the server. Returns the raw response.
  Future<Map<String, dynamic>> run(String action, [Map<String, dynamic> payload = const {}]) async {
    final r = await ref.read(deliveryRepositoryProvider).action(agreementId, action, payload);
    final out = r.getOrThrow();
    if (ref.mounted) state = AsyncData(await _load(agreementId));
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
  StreamSubscription? _sub;

  @override
  Future<DisputeView> build(String agreementId) async {
    ref.onDispose(() => _sub?.cancel());
    return _load();
  }

  Future<DisputeView> _load() async {
    final repo = ref.read(disputeCaseRepositoryProvider);
    final d = (await repo.activeForAgreement(agreementId)).getOrThrow().v;
    if (d == null) return const DisputeView();
    _sub ??= repo.observeMessages(d.id).listen((m) {
      final v = state.value;
      if (v == null || v.messages.any((x) => x.id == m.id)) return;
      state = AsyncData(DisputeView(dispute: v.dispute, evidence: v.evidence, messages: [...v.messages, m]));
    });
    final ev = (await repo.evidence(d.id)).getOrThrow();
    final msgs = (await repo.messages(d.id)).getOrThrow();
    return DisputeView(dispute: d, evidence: ev, messages: msgs);
  }

  Future<void> run(String action, Map<String, dynamic> payload) async {
    final id = action == 'open' ? 'new' : state.value!.dispute!.id;
    (await ref.read(disputeCaseRepositoryProvider).action(id, action, action == 'open' ? {...payload, 'agreementId': agreementId} : payload)).getOrThrow();
    if (ref.mounted) state = AsyncData(await _load());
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
  StreamSubscription? _sub;
  @override
  Future<List<ChatMessage>> build(String agreementId) async {
    final repo = ref.watch(chatRepositoryProvider);
    _sub = repo.observe(agreementId).listen((m) {
      final cur = state.value ?? [];
      if (cur.any((x) => x.id == m.id)) {
        state = AsyncData([for (final x in cur) x.id == m.id ? m : x]);
      } else {
        state = AsyncData([...cur, m]);
      }
    });
    ref.onDispose(() => _sub?.cancel());
    return (await repo.messages(agreementId)).getOrThrow();
  }

  Future<void> send({required List<String> participants, String? body, String? photoKey}) async {
    final uid = ref.read(userProfileProvider).value!.id;
    final m = (await ref.read(chatRepositoryProvider).send(agreementId: agreementId, participants: participants, senderId: uid, body: body, photoKey: photoKey)).getOrThrow();
    final cur = state.value ?? [];
    if (!cur.any((x) => x.id == m.id)) state = AsyncData([...cur, m]);
  }
}
