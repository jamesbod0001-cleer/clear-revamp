import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart' show GrowthRepository;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'referral_provider.g.dart';

enum ReferralStatus { invited, joined, qualified, paid, rejected }

class Referral {
  const Referral({
    required this.name,
    required this.status,
    this.qualifyingAmount,
    this.joinedAt,
  });
  final String name;
  final ReferralStatus status;
  final double? qualifyingAmount;
  final DateTime? joinedAt;
}

class ReferralSummary {
  const ReferralSummary({
    required this.code,
    required this.earned,
    required this.pending,
    required this.referrals,
  });
  final String code;
  final double earned; // available to withdraw
  final double pending; // joined but not yet qualified
  final List<Referral> referrals;
  String get link => '${AppConfig.publicBaseUrl}/r/$code';
}

/// growthAction('referralSummary') — creates the user's code on first call.
@riverpod
Future<ReferralSummary> referralSummary(Ref ref) async {
  ref.listen(liveChangesProvider, (_, next) {
    if (next.hasValue &&
        const {
          'Referral',
          'ReferralWithdrawal',
          'CashbackCredit',
          'User',
          'RECONNECTED',
        }.contains(next.value?['kind']))
      ref.invalidateSelf();
  });
  final m = Map<String, dynamic>.from(
    await runGrowth(ref.watch(growthRepositoryProvider), 'referralSummary'),
  );
  return ReferralSummary(
    code: m['code'] as String,
    earned: (m['earned'] as num? ?? 0).toDouble(),
    pending: (m['pending'] as num? ?? 0).toDouble(),
    referrals: [
      for (final r in (m['referrals'] as List? ?? []))
        Referral(
          name: r['name'] ?? 'Friend',
          status: switch (r['status']) {
            'JOINED' => ReferralStatus.joined,
            'QUALIFIED' => ReferralStatus.qualified,
            'PAID' => ReferralStatus.paid,
            'REJECTED' => ReferralStatus.rejected,
            _ => ReferralStatus.invited,
          },
          qualifyingAmount: (r['qualifyingAmount'] as num?)?.toDouble(),
          joinedAt: r['joinedAt'] == null
              ? null
              : DateTime.tryParse(r['joinedAt']),
        ),
    ],
  );
}

/// Sends the referral balance to the user's own payout bank. Returns the server message.
Future<String> withdrawReferralEarnings(GrowthRepository repo) async =>
    (Map<String, dynamic>.from(
          await runGrowth(repo, 'withdrawReferral'),
        ))['message']
        as String? ??
    'Withdrawal started';
