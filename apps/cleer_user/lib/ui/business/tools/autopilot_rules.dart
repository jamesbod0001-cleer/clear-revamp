import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Autopilot rules that already exist in the backend, keyed by their row in the Autopilot rules list.
/// Row 1 is "Chase unpaid links after 2 hours"; row 3 is "Send receipts and ask for reviews".
const realAutopilotRules = <int, (String read, String write)>{
  1: ('paymentLinkReminderSettings', 'setPaymentLinkReminders'),
  3: ('completionFollowupSettings', 'setCompletionFollowups'),
};

/// Whether a real rule is on for the signed-in seller. Null for sample mode or rules with no backend yet.
final autopilotRuleProvider = FutureProvider.autoDispose.family<bool?, int>((ref, row) async {
  final rule = realAutopilotRules[row];
  if (rule == null || ref.watch(guestModeProvider)) return null;
  final userId = ref.watch(userProfileProvider.select((p) => p.value?.id));
  if (userId == null) return null;
  final r = await runGrowth(ref.watch(growthRepositoryProvider), rule.$1);
  return r is Map && r['enabled'] == true;
});

Future<void> setAutopilotRule(WidgetRef ref, int row, bool enabled) async {
  await runGrowth(ref.read(growthRepositoryProvider), realAutopilotRules[row]!.$2, {'enabled': enabled});
  ref.invalidate(autopilotRuleProvider(row));
}
