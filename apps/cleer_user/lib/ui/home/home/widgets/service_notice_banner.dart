import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/legacy.dart';

/// A notice the Cleer team has posted for everyone: bank transfers are slow, payouts are delayed, codes by SMS are
/// late, couriers are not moving. It tells people their money is safe before they have to ask.
class ServiceNotice {
  const ServiceNotice({required this.id, required this.kind, required this.title, required this.body, required this.endsAt});
  final String id, kind, title, body;
  final DateTime endsAt;

  static ServiceNotice? fromJson(Object? j) {
    if (j is! Map) return null;
    final ends = DateTime.tryParse('${j['endsAt'] ?? ''}');
    final title = '${j['title'] ?? ''}'.trim(), body = '${j['body'] ?? ''}'.trim();
    if (ends == null || title.isEmpty || body.isEmpty) return null;
    return ServiceNotice(id: '${j['id']}', kind: '${j['kind'] ?? 'GENERAL'}', title: title, body: body, endsAt: ends);
  }
}

/// The notices to show at [now]: those still running and not closed by this person, in the order the server sent.
List<ServiceNotice> noticesToShow(List<ServiceNotice> all, Set<String> closed, DateTime now) =>
    [for (final n in all) if (n.endsAt.isAfter(now) && !closed.contains(n.id)) n];

/// Read once when Home opens and again every [CleerRules.noticeRecheck] while it stays open: one small request.
/// If it can't be read, nothing is shown; a notice is never worth an error on Home.
final serviceNoticesProvider = FutureProvider<List<ServiceNotice>>((ref) async {
  if (ref.watch(guestModeProvider)) return const [];
  try {
    final r = await runGrowth(ref.watch(growthRepositoryProvider), 'serviceNotices');
    final rows = r is Map ? r['notices'] : null;
    return [for (final j in rows is List ? rows : const []) ServiceNotice.fromJson(j)].whereType<ServiceNotice>().toList();
  } catch (_) {
    return const [];
  }
});

/// Notices this person has closed, until the app is restarted.
final closedNoticesProvider = StateProvider<Set<String>>((ref) => const {});

class ServiceNoticeBanner extends HookConsumerWidget {
  const ServiceNoticeBanner({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useEffect(() {
      final timer = Timer.periodic(CleerRules.noticeRecheck, (_) => ref.invalidate(serviceNoticesProvider));
      return timer.cancel;
    }, const []);
    final shown = noticesToShow(ref.watch(serviceNoticesProvider).value ?? const [], ref.watch(closedNoticesProvider), DateTime.now());
    if (shown.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      for (final n in shown) ...[
        Container(
          key: ValueKey('notice-${n.id}'),
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.warningLight)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.info_outline, size: 20, color: AppColors.amberStrong)),
            const Gap(10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(n.title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.secondary)),
                const Gap(2),
                Text(n.body, style: context.typo.bodySmall.copyWith(color: AppColors.amberText)),
              ]),
            ),
            IconButton(
              tooltip: tr.noticeClose,
              icon: const Icon(Icons.close, size: 18, color: AppColors.amberText),
              onPressed: () => ref.read(closedNoticesProvider.notifier).update((s) => {...s, n.id}),
            ),
          ]),
        ),
        const Gap(12),
      ],
    ]);
  }
}
