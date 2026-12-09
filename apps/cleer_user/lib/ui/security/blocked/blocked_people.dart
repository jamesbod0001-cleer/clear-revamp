// Report and block (Scam-Fake-Staff): who the signed-in person has blocked, and the list to unblock them from.
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer_api/cleer_api.dart' show kycRepositoryProvider;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

class BlockedPerson {
  const BlockedPerson({required this.userId, this.name, this.at});
  final String userId;
  final String? name;
  final DateTime? at;

  factory BlockedPerson.fromJson(Map<String, dynamic> j) =>
      BlockedPerson(userId: j['userId'] as String, name: j['name'] as String?, at: DateTime.tryParse(j['at']?.toString() ?? '')?.toLocal());
}

/// The people this account has blocked. Empty for a guest or when the list can't be read (the server still enforces).
final blockedPeopleProvider = FutureProvider.autoDispose<List<BlockedPerson>>((ref) async {
  if (ref.watch(guestModeProvider)) return const [];
  final r = await ref.read(kycRepositoryProvider).accountAction('myBlocks');
  return r.fold((j) => [for (final b in (j['blocks'] as List? ?? const [])) BlockedPerson.fromJson(Map<String, dynamic>.from(b as Map))], (_) => const []);
});

/// Ids of the people blocked, for hiding their chat messages.
final blockedIdsProvider = Provider.autoDispose<Set<String>>((ref) => {for (final b in ref.watch(blockedPeopleProvider).value ?? const <BlockedPerson>[]) b.userId});

class BlockedPeopleScreen extends ConsumerWidget {
  const BlockedPeopleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(blockedPeopleProvider);
    Future<void> unblock(BlockedPerson p) async {
      final r = await ref.read(kycRepositoryProvider).accountAction('unblockPerson', {'userId': p.userId});
      if (!context.mounted) return;
      r.fold((_) {
        ref.invalidate(blockedPeopleProvider);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.blockedUnblocked(p.name ?? tr.blockedSomeone))));
      }, (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))));
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr.blockedTitle)),
      body: list.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.secondary)),
        error: (e, _) => Center(child: Text(failureText(e))),
        data: (people) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(tr.blockedWhat, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, height: 1.4)),
            const Gap(16),
            if (people.isEmpty)
              Text(tr.blockedNone, key: const Key('blocked-none'), style: context.typo.bodyMedium.copyWith(color: AppColors.grey800))
            else
              for (final p in people)
                ListTile(
                  key: Key('blocked-${p.userId}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.name ?? tr.blockedSomeone, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  subtitle: p.at == null ? null : Text(tr.blockedSince(DateFormat('d MMM y').format(p.at!)), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                  trailing: TextButton(key: Key('unblock-${p.userId}'), onPressed: () => unblock(p), child: Text(tr.blockedUnblock)),
                ),
          ],
        ),
      ),
    );
  }
}
