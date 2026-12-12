import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_sell.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The seller's side of getting paid: money coming (Cash-4), early payout (Cash-3) and a failed payout
/// (Edge-Payout-Failed). Server: amplify/functions/shared/seller-cash-actions.ts.

enum ComingKind { afterConfirm, stage, autoRelease }

ComingKind _kind(Object? raw) => switch ('$raw') {
      'STAGE' => ComingKind.stage,
      'AUTO_RELEASE' => ComingKind.autoRelease,
      _ => ComingKind.afterConfirm,
    };

DateTime? _date(Object? raw) => raw == null ? null : DateTime.tryParse('$raw');

class ComingItem {
  const ComingItem({required this.id, required this.title, required this.amount, required this.kind, this.code, this.date, this.stage});
  final String id, title;
  final String? code, stage;
  final double amount;
  final DateTime? date;
  final ComingKind kind;
  factory ComingItem.fromJson(Map j) => ComingItem(
        id: '${j['id']}', title: '${j['title'] ?? ''}', amount: (j['amount'] as num?)?.toDouble() ?? 0, kind: _kind(j['kind']),
        code: j['code'] as String?, date: _date(j['date']), stage: j['stage'] as String?,
      );
}

class MoneyComing {
  const MoneyComing({this.items = const [], this.nextDaysTotal = 0, this.nextDaysDeals = 0});
  final List<ComingItem> items;
  final double nextDaysTotal;
  final int nextDaysDeals;
  factory MoneyComing.fromJson(Map j) => MoneyComing(
        items: [for (final i in (j['items'] as List? ?? const [])) ComingItem.fromJson(i as Map)],
        nextDaysTotal: (j['nextDaysTotal'] as num?)?.toDouble() ?? 0,
        nextDaysDeals: (j['nextDaysDeals'] as num?)?.toInt() ?? 0,
      );

  /// Items grouped by day, in order; deals with no date yet come last under null.
  List<(DateTime?, List<ComingItem>)> get byDay {
    final out = <(DateTime?, List<ComingItem>)>[];
    for (final i in items) {
      final d = i.date == null ? null : DateTime(i.date!.year, i.date!.month, i.date!.day);
      if (out.isNotEmpty && out.last.$1 == d) {
        out.last.$2.add(i);
      } else {
        out.add((d, [i]));
      }
    }
    return out;
  }
}

final moneyComingProvider = FutureProvider.autoDispose<MoneyComing>((ref) async {
  // Money on its way changes whenever a buyer pays, a deal is released or a payout lands.
  rereadOnChange(ref);
  if (ref.watch(guestModeProvider)) return SampleSell.moneyComing;
  return MoneyComing.fromJson(await runGrowth(ref.watch(growthRepositoryProvider), 'moneyComing') as Map);
});


class PayoutFailure {
  const PayoutFailure({required this.failed, this.amount, this.reason, this.failedAt, this.nextTryAt, this.waitingForYou = false, this.mayRetry = false, this.code, this.bankName, this.last4, this.payoutName});
  final bool failed, waitingForYou, mayRetry;
  final double? amount;
  final String? reason, code, bankName, last4, payoutName;
  final DateTime? failedAt, nextTryAt;
  factory PayoutFailure.fromJson(Map j) => PayoutFailure(
        failed: j['failed'] == true, amount: (j['amount'] as num?)?.toDouble(), reason: j['reason'] as String?,
        failedAt: _date(j['failedAt']), nextTryAt: _date(j['nextTryAt']), waitingForYou: j['waitingForYou'] == true,
        mayRetry: j['mayRetry'] == true, code: j['code'] as String?, bankName: j['bankName'] as String?,
        last4: j['last4'] as String?, payoutName: j['payoutName'] as String?,
      );
}

final payoutFailureProvider = FutureProvider.autoDispose.family<PayoutFailure, String>((ref, agreementId) async {
  // A payout is retried on the server; "failed" turns into "paid" without this page being reopened.
  rereadOnChange(ref, agreementId: agreementId);
  if (ref.watch(guestModeProvider)) return SampleSell.payoutFailure;
  return PayoutFailure.fromJson(await runGrowth(ref.watch(growthRepositoryProvider), 'payoutFailure', {'agreementId': agreementId}) as Map);
});

/// "Try this account again". Guest mode changes nothing.
Future<void> retryPayout(WidgetRef ref, String agreementId) async {
  if (ref.read(guestModeProvider)) return;
  await runGrowth(ref.read(growthRepositoryProvider), 'retryPayout', {'agreementId': agreementId});
  ref.invalidate(payoutFailureProvider(agreementId));
}
