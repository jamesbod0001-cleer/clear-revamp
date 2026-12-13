import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The two pricing proposals (CleerRules.firstDealsFreeOn, CleerRules.levelPerksOn), switched off until the owner
/// turns them on. While off, these providers make no call and return null, so no screen changes.
/// Server: amplify/functions/shared/proposals.ts.

/// Fee-2-Checkout: "Free · deal 3 of your first 5".
typedef FeeOffer = ({int dealNo, int of});

FeeOffer? feeOfferFromJson(Object? raw) {
  if (raw is! Map) return null;
  final n = (raw['dealNo'] as num?)?.toInt(), of = (raw['of'] as num?)?.toInt();
  return n == null || of == null ? null : (dealNo: n, of: of);
}

final feeOfferProvider = FutureProvider.autoDispose.family<FeeOffer?, String>((ref, agreementId) async {
  if (!CleerRules.firstDealsFreeOn || ref.watch(guestModeProvider)) return null;
  try {
    final j = await runGrowth(ref.watch(growthRepositoryProvider), 'feeOffer', {'agreementId': agreementId});
    return feeOfferFromJson((j as Map?)?['offer']);
  } catch (_) {
    // No line rather than a wrong one: the server decides the fee when the payment starts.
    return null;
  }
});

/// Back-5-Level: the proposed level from deals finished and Trust Score.
class ProposedLevels {
  const ProposedLevels({required this.level, required this.deals, required this.trust, required this.levels, this.nextLevel, this.dealsLeft = 0, this.trustNeeded = 0, this.minDeal = 0, this.samePersonPerYear = 0});
  final String? level, nextLevel;
  final int deals, dealsLeft, trustNeeded, samePersonPerYear;
  final num minDeal;
  final int? trust;
  final List<({String level, int deals, int trust})> levels;

  static ProposedLevels? fromJson(Object? raw) {
    if (raw is! Map || raw['on'] != true) return null;
    final next = raw['next'] as Map?;
    return ProposedLevels(
      level: raw['level'] as String?,
      deals: (raw['deals'] as num?)?.toInt() ?? 0,
      trust: (raw['trust'] as num?)?.toInt(),
      nextLevel: next?['level'] as String?,
      dealsLeft: (next?['dealsLeft'] as num?)?.toInt() ?? 0,
      trustNeeded: (next?['trustNeeded'] as num?)?.toInt() ?? 0,
      minDeal: (raw['minDeal'] as num?) ?? 0,
      samePersonPerYear: (raw['samePersonPerYear'] as num?)?.toInt() ?? 0,
      levels: [
        for (final l in (raw['levels'] as List? ?? const []))
          (level: '${(l as Map)['level']}', deals: (l['deals'] as num?)?.toInt() ?? 0, trust: (l['trust'] as num?)?.toInt() ?? 0),
      ],
    );
  }
}

final proposedLevelsProvider = FutureProvider.autoDispose<ProposedLevels?>((ref) async {
  if (!CleerRules.levelPerksOn || ref.watch(guestModeProvider)) return null;
  return ProposedLevels.fromJson(await runGrowth(ref.watch(growthRepositoryProvider), 'proposedLevel'));
});
