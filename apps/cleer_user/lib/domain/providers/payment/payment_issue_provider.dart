import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/policies/payment_issue.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The payment problem on a deal, for the person looking at it, or null. A failed read shows nothing rather than a
/// guess: the deal screen still has its own status.
final paymentIssueProvider = FutureProvider.autoDispose.family<PaymentIssue?, String>((ref, agreementId) async {
  // A late or short transfer is matched on the server; the problem shown here goes away when it is.
  rereadOnChange(ref, agreementId: agreementId);
  if (ref.watch(guestModeProvider)) return SampleBuy.paymentIssue(agreementId);
  try {
    return PaymentIssue.fromJson(await runGrowth(ref.watch(growthRepositoryProvider), 'paymentIssue', {'agreementId': agreementId}));
  } catch (_) {
    return null;
  }
});

/// The buyer says who sent a transfer from an account in another name. Returns the updated problem.
Future<PaymentIssue?> answerPayerName(WidgetRef ref, String agreementId, PayerAnswer answer) async {
  final r = await runGrowth(ref.read(growthRepositoryProvider), 'answerPayerName', {'agreementId': agreementId, 'answer': PaymentIssue.answerCode(answer)});
  ref.invalidate(paymentIssueProvider(agreementId));
  return PaymentIssue.fromJson(r);
}
