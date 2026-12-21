import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Most cases one decision may cover. The server holds the same cap and still checks and logs every case on its own.
const bulkLimit = 25;

/// The selection after a tap on [id]: removed if chosen, added if there is room under [limit], unchanged otherwise.
Set<String> toggleSelected(Set<String> selected, String id, {int limit = bulkLimit}) {
  if (selected.contains(id)) return {...selected}..remove(id);
  if (selected.length >= limit) return selected;
  return {...selected, id};
}

/// Selects up to [limit] of [ids] (the first ones in the list), or clears them when they are all chosen already.
Set<String> toggleAll(Set<String> selected, List<String> ids, {int limit = bulkLimit}) {
  final wanted = ids.take(limit).toSet();
  return wanted.every(selected.contains) ? <String>{} : wanted;
}

/// Keeps only ids that are still listed, so a case that left the queue is never sent.
Set<String> stillListed(Set<String> selected, Iterable<String> ids) => selected.intersection(ids.toSet());

/// A tick box for one case.
class BulkCheck extends StatelessWidget {
  const BulkCheck({super.key, required this.id, required this.selected, required this.onChanged, this.full = false});
  final String id;
  final bool selected, full;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) => Checkbox(
        key: ValueKey('select-$id'),
        value: selected,
        onChanged: selected || !full ? (_) => onChanged() : null,
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );
}

/// How many cases are chosen, a select-all / clear control, and the decisions that apply to all of them.
class BulkBar extends StatelessWidget {
  const BulkBar({super.key, required this.count, required this.total, required this.onToggleAll, required this.actions, this.limit = bulkLimit});
  final int count, total, limit;
  final VoidCallback onToggleAll;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final all = count > 0 && count >= (total < limit ? total : limit);
    return Container(
      key: const ValueKey('bulk-bar'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: AppColors.surfaceMuted, border: Border.all(color: kitLine), borderRadius: BorderRadius.circular(10)),
      child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        TextButton(onPressed: total == 0 ? null : onToggleAll, child: Text(all ? 'Clear' : total > limit ? 'Select first $limit' : 'Select all')),
        Text(count == 0 ? 'Choose cases to decide several at once (up to $limit).' : '$count chosen${count >= limit ? ' · the most at once' : ''}',
            style: const TextStyle(fontSize: 13, color: kitInk)),
        ...actions,
      ]),
    );
  }
}

/// Sends one decision for every chosen case. The server checks and logs each case, and asks a second admin first
/// whenever the decision needs one for a single case.
Future<bool> runBulkIdentityAction(BuildContext context, WidgetRef ref, String action, Set<String> ids, {required String confirmText}) =>
    runAdminAction(context, ref, 'identity.bulk', {'action': action, 'ids': ids.toList()}, sensitive: true, confirmText: confirmText);
