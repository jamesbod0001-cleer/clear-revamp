import 'package:cleer_core/config/app_config.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart' show GrowthRepository;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'payment_link_provider.g.dart';

class LinkSeller {
  const LinkSeller({required this.name, required this.verified, this.business, this.trust, this.completed = 0});
  final String name;
  final bool verified;
  final String? business;
  final int? trust;
  final int completed;
}

class PaymentLink {
  const PaymentLink({required this.id, required this.title, required this.slug, required this.handle, this.amount, this.views = 0, this.paidCount = 0, this.active = true, this.seller});
  final String id;
  final String title;
  final String slug;
  final String handle;
  final double? amount; // null = buyer enters amount
  final int views;
  final int paidCount;
  final bool active;
  final LinkSeller? seller; // public lookup only
  String get url => '${AppConfig.publicBaseUrl}/p/$handle/$slug';

  factory PaymentLink.fromJson(Map j) => PaymentLink(
        id: j['id'], title: j['title'], slug: j['slug'], handle: j['handle'], amount: (j['amount'] as num?)?.toDouble(),
        views: j['views'] ?? 0, paidCount: j['paidCount'] ?? 0, active: j['active'] != false,
        seller: j['seller'] == null ? null : LinkSeller(name: j['seller']['name'], verified: j['seller']['verified'] == true, business: j['seller']['business'], trust: j['seller']['trust'], completed: j['seller']['completed'] ?? 0),
      );
}

/// Seller's links. Writes go through growthAction (server-generated slug).
@Riverpod(keepAlive: true)
class UserPaymentLinks extends _$UserPaymentLinks {
  @override
  Future<List<PaymentLink>> build() async =>
      [for (final j in (await runGrowth(ref.watch(growthRepositoryProvider), 'myPaymentLinks') as List? ?? [])) PaymentLink.fromJson(j)];

  Future<PaymentLink> create({required String title, double? amount}) async {
    final l = PaymentLink.fromJson(await runGrowth(ref.read(growthRepositoryProvider), 'createPaymentLink', {'title': title, 'amount': amount}));
    state = AsyncData([l, ...?state.value]);
    return l;
  }

  Future<void> setActive(String id, bool active) async {
    await runGrowth(ref.read(growthRepositoryProvider), 'setPaymentLinkActive', {'id': id, 'active': active});
    ref.invalidateSelf();
  }
}

/// Public buyer checkout (API key — works signed out). Counts a view.
@riverpod
Future<PaymentLink?> publicPaymentLink(Ref ref, String handle, String slug) async {
  final j = await runPublic(ref.watch(growthRepositoryProvider), 'paymentLink', {'handle': handle, 'slug': slug});
  return j == null ? null : PaymentLink.fromJson(j);
}

/// Creates an AWAITING_FUNDING agreement (buyer = caller). Price is read server-side for fixed-price links.
Future<String> createAgreementFromLink(GrowthRepository repo, String linkId, double amount) async =>
    (Map<String, dynamic>.from(await runGrowth(repo, 'createAgreementFromLink', {'linkId': linkId, 'amount': amount})))['id'] as String;
