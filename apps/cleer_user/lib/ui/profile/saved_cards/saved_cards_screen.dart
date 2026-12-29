// Saved cards (amplify/functions/shared/saved-cards.ts): the cards a buyer kept to pay faster, and removing one.
import 'package:cleer/domain/providers/saved_cards/saved_cards_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class SavedCardsScreen extends ConsumerWidget {
  const SavedCardsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offer = ref.watch(savedCardsProvider);

    Future<void> remove(SavedCard card) async {
      final sure = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr.savedCardRemoveTitle),
          content: Text('${card.label}\n\n${tr.savedCardRemoveBody}'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr.savedCardKeep)),
            TextButton(key: const Key('confirm-remove-card'), onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr.savedCardRemove)),
          ],
        ),
      );
      if (sure != true || !context.mounted) return;
      try {
        await ref.read(savedCardsApiProvider).delete(card.id);
        ref.invalidate(savedCardsProvider);
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.savedCardRemoved)));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr.savedCardsTitle)),
      body: offer.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.secondary)),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(tr.savedCardsLoadFailed, textAlign: TextAlign.center))),
        data: (o) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(tr.savedCardsNote, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, height: 1.4)),
            const Gap(16),
            if (o.cards.isEmpty)
              Text(tr.savedCardsEmpty, key: const Key('saved-cards-none'), style: context.typo.bodyMedium.copyWith(color: AppColors.grey800))
            else ...[
              if (!o.usable) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(tr.savedCardsHeld, style: context.typo.bodySmall.copyWith(color: AppColors.grey800))),
              for (final card in o.cards)
                ListTile(
                  key: Key('saved-card-${card.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: PhosphorIcon(PhosphorIconsDuotone.creditCard, color: AppColors.brandDeep),
                  title: Text(card.label, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  subtitle: Text(tr.savedCardExpires(card.expiry), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                  trailing: TextButton(key: Key('remove-card-${card.id}'), onPressed: () => remove(card), child: Text(tr.savedCardRemove)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
