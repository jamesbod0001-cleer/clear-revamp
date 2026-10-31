import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'promo_provider.g.dart';

enum PromoKind { firstTransactionFree, winback, exitOffer }

class Promo {
  const Promo({required this.id, required this.kind, required this.label, required this.maxAmount, this.usesLeft = 1, this.expiresAt});
  final String id;
  final PromoKind kind;
  final String label;
  final double maxAmount; // fee waived only when agreement amount ≤ this
  final int usesLeft;
  final DateTime? expiresAt;
}

/// The single active fee promo. Pass promo.id as Agreement.promoId on create;
/// track-account-volume re-validates it and sets feeWaived (never trust the client total).
@riverpod
Future<Promo?> activePromo(Ref ref) async {
  final j = await runGrowth(ref.watch(growthRepositoryProvider), 'activePromo');
  if (j == null) return null;
  return Promo(
    id: j['id'], label: j['label'], maxAmount: (j['maxAmount'] as num).toDouble(), usesLeft: j['usesLeft'] ?? 1,
    kind: switch (j['kind']) { 'WINBACK' => PromoKind.winback, 'EXIT_OFFER' => PromoKind.exitOffer, _ => PromoKind.firstTransactionFree },
    expiresAt: j['expiresAt'] == null ? null : DateTime.tryParse(j['expiresAt']),
  );
}
