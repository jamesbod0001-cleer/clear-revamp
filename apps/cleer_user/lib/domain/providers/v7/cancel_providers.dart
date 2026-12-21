import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer_core/cleer_core.dart' show PayoutDestination;
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// v7 · cancellation & refunds. All decisions are made on the server (amplify/functions/shared/cancel.ts);
/// the app only asks "what can I do?" (cancelOptions) and sends the user's choice.
Map<String, dynamic> _m(dynamic v) =>
    v == null ? <String, dynamic>{} : Map<String, dynamic>.from(v as Map);

class RefundPreview {
  RefundPreview(Map<String, dynamic> m)
    : refund = (m['refund'] as num? ?? 0).toDouble(),
      feeKept = (m['feeKept'] as num? ?? 0).toDouble(),
      recoverFromSeller = (m['recoverFromSeller'] as num? ?? 0).toDouble(),
      feeToBuyer = m['feeToBuyer'] == true;
  final double refund, feeKept, recoverFromSeller;
  final bool feeToBuyer;
}

class CancelRequestInfo {
  CancelRequestInfo(Map<String, dynamic> m)
    : status = m['status'] as String,
      byMe = m['byMe'] == true,
      reason = m['reason'] as String?,
      respondBy = DateTime.tryParse(m['respondBy'] as String? ?? '')?.toLocal(),
      needsReview = m['needsReview'] == true;
  final String
  status; // PENDING · DECLINED · REVIEW · APPROVED · REVIEW_REJECTED · EXPIRED · WITHDRAWN
  final bool byMe, needsReview;
  final String? reason;
  final DateTime? respondBy;
}

class CancelOptions {
  CancelOptions(Map<String, dynamic> m)
    : status = m['status'] as String? ?? '',
      isBuyer = m['isBuyer'] == true,
      paid = (m['paid'] as num? ?? 0).toDouble(),
      shipped = m['shipped'] == true,
      lateBookingCancelled = m['lateBookingCancelled'] == true,
      autoReleaseBlocked = m['autoReleaseBlocked'] == true,
      inspectionWindowSec = (m['inspectionWindowSec'] as num?)?.toInt(),
      canCancelNow = m['canCancelNow'] == true,
      canDecline = m['canDecline'] == true,
      cancelNowReason = m['cancelNowReason'] as String? ?? 'UNPAID',
      canRequest = m['canRequest'] == true,
      cancelTrustPenalty = (m['cancelTrustPenalty'] as num?)?.toInt() ?? 0,
      mustDispute = m['mustDispute'] == true,
      canNoDelivery = m['canNoDelivery'] == true,
      noDeliveryFrom = DateTime.tryParse(
        m['noDeliveryFrom'] as String? ?? '',
      )?.toLocal(),
      acceptBy = DateTime.tryParse(m['acceptBy'] as String? ?? '')?.toLocal(),
      payBy = DateTime.tryParse(m['payBy'] as String? ?? '')?.toLocal(),
      acceptedAt = DateTime.tryParse(
        m['acceptedAt'] as String? ?? '',
      )?.toLocal(),
      proposedAmount = (m['proposedAmount'] as num?)?.toDouble(),
      proposalNote = m['proposalNote'] as String?,
      request = m['request'] == null
          ? null
          : CancelRequestInfo(_m(m['request'])),
      previews = {
        for (final e in _m(m['refundPreview']).entries)
          if (e.value != null) e.key: RefundPreview(_m(e.value)),
      };
  final String status, cancelNowReason;
  /// Trust Score points the user loses by cancelling now (0 unless the other side has accepted and it isn't funded).
  final int cancelTrustPenalty;
  final int? inspectionWindowSec;
  final bool isBuyer,
      shipped,
      lateBookingCancelled,
      autoReleaseBlocked,
      canCancelNow,
      canDecline,
      canRequest,
      mustDispute,
      canNoDelivery;
  final double paid;
  final DateTime? noDeliveryFrom, acceptBy, payBy, acceptedAt;
  /// A price the seller proposed for the buyer's offer, waiting for the buyer's answer.
  final double? proposedAmount;
  final String? proposalNote;
  final CancelRequestInfo? request;
  final Map<String, RefundPreview> previews;
}

final cancelOptionsProvider = FutureProvider.autoDispose
    .family<CancelOptions, String>((ref, agreementId) async {
      // The other side can ask to cancel, ship, or pay while this page is open: the choices change with the deal.
      rereadOnChange(ref, agreementId: agreementId);
      if (ref.watch(guestModeProvider))
        return CancelOptions(SampleData.cancelOptions(agreementId));
      return CancelOptions(
        _m(
          await runGrowth(
            ref.watch(growthRepositoryProvider),
            'cancelOptions',
            {'agreementId': agreementId},
          ),
        ),
      );
    });

/// One line for the refund tile when a deal has several refund rows (a refused try, then a retry; or part-refunds).
/// Money on its way or arrived always wins over a refused try, and the amounts are added up.
class RefundSummary {
  const RefundSummary({required this.amount, required this.status, required this.feeRefunded, required this.feeKept});
  final num amount, feeKept;
  final String status;
  final bool feeRefunded;

  static RefundSummary? of(List<Map> refunds) {
    if (refunds.isEmpty) return null;
    final rows = [...refunds]..sort((a, b) => '${a['createdAt'] ?? ''}'.compareTo('${b['createdAt'] ?? ''}'));
    final live = rows.where((r) => r['status'] == 'SUCCESSFUL' || r['status'] == 'PENDING').toList();
    final shown = live.isEmpty ? [rows.last] : live;
    return RefundSummary(
      amount: shown.fold<num>(0, (sum, r) => sum + (r['amount'] as num? ?? 0)),
      status: live.isEmpty ? '${rows.last['status'] ?? 'PENDING'}' : live.every((r) => r['status'] == 'SUCCESSFUL') ? 'SUCCESSFUL' : 'PENDING',
      feeRefunded: shown.last['feeRefunded'] == true,
      feeKept: shown.last['feeKept'] as num? ?? 0,
    );
  }
}

final refundStatusProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, agreementId) async {
      // A refund moves from "being prepared" to "sent" to "arrived" on the server.
      rereadOnChange(ref, agreementId: agreementId);
      if (ref.watch(guestModeProvider)) return const {};
      return _m(
        await runGrowth(ref.watch(growthRepositoryProvider), 'refundStatus', {
          'agreementId': agreementId,
        }),
      );
    });

Future<Map<String, dynamic>> _act(
  WidgetRef ref,
  String action,
  String agreementId, [
  Map<String, dynamic> extra = const {},
]) async {
  final r = _m(
    await runGrowth(ref.read(growthRepositoryProvider), action, {
      'agreementId': agreementId,
      ...extra,
    }),
  );
  ref.invalidate(cancelOptionsProvider(agreementId));
  return r;
}

Future<Map<String, dynamic>> acceptAsSeller(
  Ref ref,
  String agreementId, {
  String? payoutAccountNumber,
  String? payoutBankCode,
}) async => _m(
  await runGrowth(ref.read(growthRepositoryProvider), 'acceptAsSeller', {
    'agreementId': agreementId,
    if (payoutAccountNumber != null) 'payoutAccountNumber': payoutAccountNumber,
    if (payoutBankCode != null) 'payoutBankCode': payoutBankCode,
  }),
);

Future<Map<String, dynamic>> cancelNow(
  WidgetRef ref,
  String id, {
  String? reason,
  bool decline = false,
}) => _act(ref, 'cancelNow', id, {
  'reason': ?reason,
  if (decline) 'decline': true,
});
Future<Map<String, dynamic>> requestCancel(
  WidgetRef ref,
  String id,
  String reason,
) => _act(ref, 'cancelRequest', id, {'reason': reason});
Future<Map<String, dynamic>> respondCancel(
  WidgetRef ref,
  String id,
  bool accept,
) => _act(ref, 'cancelRespond', id, {'accept': accept});
Future<Map<String, dynamic>> withdrawCancel(WidgetRef ref, String id) =>
    _act(ref, 'cancelWithdraw', id);
Future<Map<String, dynamic>> cancelForNoDelivery(WidgetRef ref, String id) =>
    _act(ref, 'cancelNoDelivery', id);

Future<Map<String, dynamic>> acceptBuyerInvitation(
  Ref ref,
  String shortCode,
  PayoutDestination payout, {
  bool acceptOverLimit = false,
}) async => _m(
  await runGrowth(ref.read(growthRepositoryProvider), 'acceptBuyerInvitation', {
    'shortCode': shortCode,
    'payoutAccountNumber': payout.accountNumber,
    'payoutBankCode': payout.bankCode,
    // Edge-Limit-Mid: accept over the limit, payout held (the server works out the part over and may refuse).
    if (acceptOverLimit) 'acceptOverLimit': true,
  }),
);


/// The bank account a pay-to-a-bank-account deal pays into, as the invited seller may see it: enough to recognise
/// their own account, never the full number.
class NamedPayout {
  const NamedPayout({required this.bankCode, required this.last4, this.accountName});
  final String bankCode, last4;
  final String? accountName;

  /// One of the seller's saved payout banks is the account the buyer named.
  bool matches(PayoutDestination d) => d.bankCode == bankCode && d.accountNumber.endsWith(last4);

  static NamedPayout? fromJson(Map<String, dynamic> j) {
    final code = '${j['bankCode'] ?? ''}', last4 = '${j['last4'] ?? ''}';
    if (j['locked'] != true || code.isEmpty || last4.length != 4) return null;
    final name = '${j['accountName'] ?? ''}'.trim();
    return NamedPayout(bankCode: code, last4: last4, accountName: name.isEmpty ? null : name);
  }
}

/// Null for an ordinary deal (the seller picks any payout bank of their own), and when the server cannot say.
final namedPayoutProvider = FutureProvider.autoDispose.family<NamedPayout?, String>((ref, shortCode) async {
  if (ref.watch(guestModeProvider)) return null;
  try {
    return NamedPayout.fromJson(_m(await runGrowth(ref.watch(growthRepositoryProvider), 'namedPayout', {'shortCode': shortCode})));
  } catch (_) {
    return null;
  }
});
