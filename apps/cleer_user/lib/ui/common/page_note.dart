import 'package:cleer/domain/providers/page_notes_store.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A tiny note at the top of a seller page saying, in one sentence, what the page is for. The seller can close it;
/// the "?" at the top of the page ([PageNoteHelpButton]) brings it back.
class PageNote extends ConsumerWidget {
  const PageNote({super.key, required this.id, required this.text, this.icon, this.bottomGap = 12});
  final String id, text;
  final IconData? icon;

  /// Space under the note, so a closed note leaves no gap behind.
  final double bottomGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(pageNotesProvider);
    if (hidden == null || hidden.contains(id)) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: bottomGap),
      child: Container(
        key: ValueKey('page-note-$id'),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          PhosphorIcon(icon ?? PhosphorIconsFill.lightbulb, size: 18, color: AppColors.brandDeep),
          const Gap(10),
          Expanded(child: Text(text, style: context.typo.bodySmall.copyWith(color: AppColors.brandDeep, height: 1.35))),
          IconButton(
            key: ValueKey('page-note-close-$id'),
            tooltip: tr.pageNoteClose,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            icon: PhosphorIcon(PhosphorIconsRegular.x, size: 14, color: AppColors.brandDeep),
            onPressed: () => ref.read(pageNotesProvider.notifier).hide(id),
          ),
        ]),
      ),
    );
  }
}

/// The "?" that shows a closed page note again. It is only there while the note is closed.
class PageNoteHelpButton extends ConsumerWidget {
  const PageNoteHelpButton({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!(ref.watch(pageNotesProvider)?.contains(id) ?? false)) return const SizedBox.shrink();
    return IconButton(
      key: ValueKey('page-note-help-$id'),
      tooltip: tr.pageNoteShow,
      icon: PhosphorIcon(PhosphorIconsRegular.question, size: 22),
      onPressed: () => ref.read(pageNotesProvider.notifier).show(id),
    );
  }
}
