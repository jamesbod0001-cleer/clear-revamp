// Business tools that work on one deal (Tracking link, Split payout, Job stages, Deliver work): for signed-in sellers
// they list only the deals the tool applies to, and a tap goes straight to the place in that deal where it is done.
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/split_payout_sheet.dart' show showSplitPayouts;
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _live = [AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease];

bool _isSeller(Agreement a, String? me) => me != null && (a.recipientId ?? a.recipient?.id) == me;

/// Each tool: title, one line about it, which deals it applies to, what to say when there are none, and where a tap goes.
class DealTool {
  const DealTool(this.title, this.intro, this.applies, this.empty, this.open, this.icon);
  final String title, intro, empty;
  final bool Function(Agreement a, String? me) applies;
  final void Function(BuildContext context, String id) open;
  final IconData icon;
}

/// Built on each read, so the words follow the app's language.
Map<String, DealTool> get dealTools => <String, DealTool>{
  'track': DealTool(
    tr.rtTrackTitle,
    tr.rtTrackIntro,
    (a, me) => _isSeller(a, me) && a.category == AgreementCategory.physicalGoods && _live.contains(a.status),
    tr.rtTrackEmpty,
    (context, id) => DeliveryRoute(id: id).push(context),
    PhosphorIconsBold.path,
  ),
  'split': DealTool(
    tr.rtSplitTitle,
    tr.rtSplitIntro,
    (a, me) => _isSeller(a, me) && a.disbursementType == DisbursementType.oneTime && a.currency == 'NGN' && _live.contains(a.status),
    tr.rtSplitEmpty,
    (context, id) => showSplitPayouts(context, id),
    PhosphorIconsBold.arrowsSplit,
  ),
  'job': DealTool(
    tr.rtJobTitle,
    tr.rtJobIntro,
    (a, me) => _isSeller(a, me) && a.disbursementType == DisbursementType.milestones && _live.contains(a.status),
    tr.rtJobEmpty,
    (context, id) => AgreementDetailsRoute(id: id).push(context),
    PhosphorIconsBold.listChecks,
  ),
  'deliver': DealTool(
    tr.rtDeliverTitle,
    tr.rtDeliverIntro,
    (a, me) => _isSeller(a, me) && a.category != AgreementCategory.physicalGoods && _live.contains(a.status),
    tr.rtDeliverEmpty,
    (context, id) => AgreementDetailsRoute(id: id).push(context),
    PhosphorIconsBold.paperPlaneTilt,
  ),
};

class RealDealPickerScreen extends ConsumerWidget {
  const RealDealPickerScreen({super.key, required this.toolKey});
  final String toolKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tool = dealTools[toolKey]!;
    final me = ref.watch(userProfileProvider).value;
    final all = ref.watch(userOngoingAgreementsProvider);
    final deals = [for (final a in all.value ?? const <Agreement>[]) if (a.id != null && tool.applies(a, me?.id)) a];
    return PScreen(
      title: tool.title,
      children: [
        Text(tool.intro, style: pt(14, c: PC.slate, h: 1.5)),
        if (all.isLoading && !all.hasValue)
          PNote(tone: PTone.grey, spin: true, body: tr.rtDealsLoading)
        else if (all.hasError && !all.hasValue)
          PNote(tone: PTone.red, body: tr.rtDealsFailed)
        else if (deals.isEmpty)
          PNote(tone: PTone.grey, icon: PhosphorIconsFill.info, body: tool.empty)
        else
          for (final a in deals)
            PBox(
              key: ValueKey('deal-${a.id}'),
              onTap: () => tool.open(context, a.id!),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: PC.soft, borderRadius: BorderRadius.circular(12)),
                  child: Center(child: PhosphorIcon(tool.icon, size: 20, color: PC.navy)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(a.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(14, w: w6)),
                    const SizedBox(height: 3),
                    Text('${a.counterpartyName(me)} · ${a.getStatusText(context)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(12, c: PC.mute)),
                  ]),
                ),
                const SizedBox(width: 8),
                Text(naira(a.amount), style: pt(15, w: w7, c: PC.navy)),
                const SizedBox(width: 4),
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: PC.mute),
              ]),
            ),
      ],
    );
  }
}
