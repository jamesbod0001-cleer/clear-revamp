import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What keeps a shop out of Find a product. Server: storefront-action `findability` (shared/shop-findability.ts).
enum FindIssue { paused, notVerified, noBank, lostDispute, searchOff, noArea, noProduct }

const _codes = {
  'PAUSED': FindIssue.paused, 'NOT_VERIFIED': FindIssue.notVerified, 'NO_BANK': FindIssue.noBank, 'LOST_DISPUTE': FindIssue.lostDispute,
  'SEARCH_OFF': FindIssue.searchOff, 'NO_AREA': FindIssue.noArea, 'NO_PRODUCT': FindIssue.noProduct,
};

/// The issues the server named, in its order. Codes this app does not know are left out.
List<FindIssue> findIssuesOf(Object? json) =>
    [for (final code in (json is Map ? json['issues'] as List? : null) ?? const []) if (_codes[code] case final issue?) issue];

/// Null while it is being checked or when it could not be checked: the card then stays away.
final shopFindabilityProvider = FutureProvider.autoDispose<List<FindIssue>?>((ref) async {
  if (ref.watch(guestModeProvider)) return const [];
  final r = await ref.watch(storefrontRepositoryProvider).action('findability');
  return r.fold((json) => findIssuesOf(json), (_) => null);
});

/// "Can buyers find you?": one line when the shop shows in Find a product, or each thing that hides it with a
/// button that fixes it.
class FindabilityCard extends StatelessWidget {
  const FindabilityCard({super.key, required this.issues, required this.onFix});
  final List<FindIssue> issues;
  final void Function(FindIssue issue) onFix;

  static (String, String?) _copy(FindIssue issue) => switch (issue) {
        FindIssue.paused => (tr.findablePaused, tr.goLive),
        FindIssue.notVerified => (tr.findableNotVerified, tr.findableFixVerify),
        FindIssue.noBank => (tr.findableNoBank, tr.findableFixBank),
        FindIssue.lostDispute => (tr.findableLostDispute, null),
        FindIssue.searchOff => (tr.findableSearchOff, tr.findableFixSearch),
        FindIssue.noArea => (tr.findableNoArea, tr.findableFixArea),
        FindIssue.noProduct => (tr.findableNoProduct, tr.addListing),
      };

  @override
  Widget build(BuildContext context) {
    if (issues.isEmpty) {
      return KitBanner(key: const Key('findable-yes'), tone: KitTone.good, icon: PhosphorIconsFill.magnifyingGlass, text: tr.findableYes);
    }
    return KitCard(
      key: const Key('findable-no'),
      borderColor: AppColors.amberText.withValues(alpha: 0.35),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          PhosphorIcon(PhosphorIconsFill.eyeSlash, size: 18, color: AppColors.amberText),
          const Gap(8),
          Expanded(child: Text(tr.findableNoTitle, style: context.typo.titleSmall)),
        ]),
        const Gap(2),
        Text(tr.findableNoSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        for (final issue in issues) ...[
          const Divider(height: 20, color: AppColors.surfaceSoft),
          Row(children: [
            Expanded(child: Text(_copy(issue).$1, style: context.typo.bodyMedium)),
            if (_copy(issue).$2 case final label?) ...[
              const Gap(8),
              FilledButton.tonal(
                key: Key('findable-fix-${issue.name}'),
                // The app's buttons fill the width by default; this one sits at the end of its row.
                style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 14), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                onPressed: () => onFix(issue),
                child: Text(label),
              ),
            ],
          ]),
        ],
      ]),
    );
  }
}
