import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart' show Agreement;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/ui/core/format/naira.dart';

String _naira(num v) => naira(v);

/// The buyer's answer to a seller who asked for a different price: agree (the deal's price changes and the seller
/// then accepts as usual) or keep the price they offered. Nothing has been paid either way.
class PriceProposalCard extends HookConsumerWidget {
  const PriceProposalCard({super.key, required this.agreement, required this.proposed, this.note, this.sellerName});
  final Agreement agreement;
  final double proposed;
  final String? note;
  final String? sellerName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final who = sellerName?.trim().isNotEmpty == true ? sellerName!.trim() : 'The seller';
    Future<void> answer(bool agree) async {
      if (busy.value) return;
      busy.value = true;
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'answerPriceProposal', {'agreementId': agreement.id, 'agree': agree});
        ref.invalidate(agreementDetailsProvider(agreement.id!));
        ref.invalidate(cancelOptionsProvider(agreement.id!));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(agree ? 'Price changed to ${_naira(proposed)}. We told $who to accept.' : 'You kept ${_naira(agreement.amount)}. We told $who.')));
        }
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.amberBright, width: 1.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const PhosphorIcon(PhosphorIconsFill.tag, size: 18, color: AppColors.amberText),
          const SizedBox(width: 8),
          Expanded(child: Text('$who asked for a different price', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.grey1000))),
        ]),
        const SizedBox(height: 10),
        Text.rich(TextSpan(style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey800), children: [
          const TextSpan(text: 'You offered '),
          TextSpan(text: _naira(agreement.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
          const TextSpan(text: '. They ask for '),
          TextSpan(text: _naira(proposed), style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
          const TextSpan(text: '.'),
        ])),
        if (note != null && note!.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('“${note!.trim()}”', style: const TextStyle(fontSize: 13, height: 1.4, fontStyle: FontStyle.italic, color: AppColors.grey700)),
        ],
        const SizedBox(height: 6),
        const Text('You haven’t paid anything. If you agree, they accept and you pay through Cleer as usual.',
            style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey600)),
        const SizedBox(height: 12),
        FilledButton(onPressed: busy.value ? null : () => answer(true), child: Text('Agree to ${_naira(proposed)}')),
        const SizedBox(height: 6),
        OutlinedButton(onPressed: busy.value ? null : () => answer(false), child: Text('Keep ${_naira(agreement.amount)}')),
      ]),
    );
  }
}
