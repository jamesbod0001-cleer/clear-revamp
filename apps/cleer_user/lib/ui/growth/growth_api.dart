import 'dart:convert';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/config/app_config.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The shop's growth hub from storefront-action `growthHub`: last 7 days, tagged links, brand profile, store, items.
final growthHubProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final r = await ref.watch(storefrontRepositoryProvider).action('growthHub');
  return r.fold((m) => m, (e) => throw e);
});

/// The seller side of the WhatsApp assistant (vendor-ai): drafts, offers to opted-in buyers, results.
/// Cleer staff approve every offer before it is queued; the seller's approval alone never sends anything.
class VendorAiApi {
  const VendorAiApi();
  Future<Map<String, dynamic>> call(String action, [Map<String, dynamic> payload = const {}]) async {
    final r = await Amplify.API.mutate(request: GraphQLRequest<String>(
      document: r'mutation Vendor($action: String!, $payload: AWSJSON) { vendorAiAction(action: $action, payload: $payload) }',
      variables: {'action': action, 'payload': jsonEncode(payload)},
      authorizationMode: APIAuthorizationType.userPools,
    )).response;
    if (r.errors.isNotEmpty || r.data == null) throw StateError(r.errors.isEmpty ? 'VENDOR_AI_FAILED' : r.errors.first.message);
    dynamic value = (jsonDecode(r.data!) as Map)['vendorAiAction'];
    for (var i = 0; value is String && i < 4; i++) {
      value = jsonDecode(value);
    }
    if (value is! Map) throw const FormatException('Invalid response');
    return Map<String, dynamic>.from(value);
  }
}

final vendorAiApiProvider = Provider<VendorAiApi>((_) => const VendorAiApi());

/// The seller's campaigns (drafts and offers), or null when the assistant is not switched on for this backend or shop.
final vendorStatusProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  try {
    return await ref.watch(vendorAiApiProvider).call('status');
  } catch (_) {
    return null;
  }
});

/// How many buyers asked for the shop's offers (consent in the last 90 days), or null when unknown.
final optedInProvider = FutureProvider.autoDispose<int?>((ref) async {
  try {
    final r = await ref.watch(vendorAiApiProvider).call('report');
    final lead = r['leadActivity'];
    return lead is Map && lead['optedInOffers'] is num ? (lead['optedInOffers'] as num).toInt() : null;
  } catch (_) {
    return null;
  }
});

List<Map<String, dynamic>> campaignsOf(Map<String, dynamic>? status) =>
    [for (final c in status?['campaigns'] as List? ?? const []) if (c is Map) Map<String, dynamic>.from(c)];

/// Drafts the seller has not answered yet: they approve (sellerApprove) or reject (cancel) each one.
List<Map<String, dynamic>> waitingDrafts(Map<String, dynamic>? status) =>
    campaignsOf(status).where((c) => c['status'] == 'DRAFT' && c['sellerApprovedAt'] == null).toList();

/// A shop link tagged for one place, e.g. https://…/s/amakas-kicks?src=ig-bio.
String taggedLink(String handle, String tag) => '${AppConfig.publicBaseUrl}/s/$handle?src=$tag';

/// Same rule as the server (shared/growth-hub.ts): 1–24 small letters, numbers or dashes, not starting or ending with one.
final shareTagPattern = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,22}[a-z0-9])?$');

/// A time shown in Lagos time (WAT, UTC+1).
String wat(Object? value) {
  final d = DateTime.tryParse('$value')?.toUtc().add(const Duration(hours: 1));
  if (d == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)} WAT';
}

/// Tomorrow at 10:00 Lagos time, as UTC: inside the 08:00–20:00 sending hours and within the 7-day limit.
DateTime nextOfferTime(DateTime now) {
  final lagos = now.toUtc().add(const Duration(hours: 1));
  return DateTime.utc(lagos.year, lagos.month, lagos.day + 1, 10).subtract(const Duration(hours: 1));
}
