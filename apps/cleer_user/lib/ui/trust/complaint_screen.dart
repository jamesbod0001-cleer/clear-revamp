import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, runGrowth;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart' show PaymentSteps;
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What a complaint can be about, as the server names them (functions/shared/complaint.ts).
const complaintTopics = ['DISPUTE_DECISION', 'FEE_OR_REFUND', 'STAFF', 'ACCOUNT', 'OTHER'];

String complaintTopicLabel(String topic) => switch (topic) {
      'DISPUTE_DECISION' => tr.buyComplaintTopicDecision,
      'FEE_OR_REFUND' => tr.buyComplaintTopicFee,
      'STAFF' => tr.buyComplaintTopicStaff,
      'ACCOUNT' => tr.buyComplaintTopicAccount,
      _ => tr.buyComplaintTopicOther,
    };

/// Who looks at a complaint, in order, and how long each step takes. The times are the app's own rules
/// ([CleerRules]): a person replies within a working day, a dispute is decided within 72 hours, the complaints
/// officer aims to resolve it within [CleerRules.complaintResolveDays] days, then the regulators.
List<(String, String)> complaintLadder() => [
      (tr.ckxLadderSupport, tr.buyComplaintReplyWithin(CleerRules.complaintReplyWorkingDays)),
      (tr.ckxLadderDisputes, tr.ckxLadderDisputesBody(CleerRules.disputeDecision.inHours)),
      (tr.ckxLadderOfficer, tr.ckxLadderOfficerBody(CleerRules.complaintResolveDays)),
      (tr.ckxLadderCbn, tr.ckxLadderCbnBody(CleerRules.complaintResolveDays)),
      (tr.ckxLadderFccpc, tr.ckxLadderFccpcBody),
    ];

/// Profile → Make a complaint: a complaint about Cleer itself (a problem with a deal is reported from the deal, so its
/// money stays held). Sending it opens a staff case and gives a complaint number to keep.
class ComplaintScreen extends HookConsumerWidget {
  const ComplaintScreen({super.key, this.dealCode});
  final String? dealCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topic = useState<String?>(null);
    final text = useTextEditingController();
    final code = useTextEditingController(text: dealCode ?? '');
    final busy = useState(false);
    final reference = useState<String?>(null);
    useListenable(text);
    final ready = topic.value != null && text.text.trim().length >= 10 && !busy.value;

    void send() => guestGuard(context, ref, () async {
          busy.value = true;
          try {
            final r = await runGrowth(ref.read(growthRepositoryProvider), 'complaint', {
              'topic': topic.value,
              'text': text.text.trim(),
              if (code.text.trim().isNotEmpty) 'dealCode': code.text.trim(),
            });
            reference.value = (r as Map)['reference'] as String?;
          } catch (e) {
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
          } finally {
            busy.value = false;
          }
        });

    final sent = reference.value;
    if (sent != null) {
      return FlowPage(
        title: tr.trustMakeComplaint,
        primaryLabel: tr.buyComplaintOpenChat,
        onPrimary: () => HelpSupportRoute().push(context),
        children: [
          FlowHeading(tr.buyComplaintSent, sub: tr.buyComplaintSentBody(sent)),
          KitBanner(key: const Key('complaint-sent'), tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, title: sent, text: tr.trustComplaintRef),
        ],
      );
    }

    return FlowPage(
      title: tr.trustMakeComplaint,
      listenText: tr.buyComplaintIntro,
      primaryLabel: tr.buyComplaintSend,
      primaryKey: const Key('complaint-send'),
      onPrimary: ready ? send : null,
      children: [
        FlowHeading(tr.trustMakeComplaint, sub: tr.buyComplaintIntro),
        FlowLabel(tr.buyComplaintAbout),
        KitChips(children: [
          for (final t in complaintTopics)
            KitChip(key: Key('complaint-$t'), label: complaintTopicLabel(t), selected: topic.value == t, onTap: () => topic.value = t),
        ]),
        const Gap(16),
        FlowLabel(tr.buyComplaintWhat),
        TextField(
          key: const Key('complaint-text'),
          controller: text,
          minLines: 3,
          maxLines: 8,
          maxLength: 4000,
          decoration: InputDecoration(hintText: tr.buyComplaintWhatHint, counterText: ''),
        ),
        if (text.text.trim().isNotEmpty && text.text.trim().length < 10) ...[const Gap(4), KitNote(text: tr.buyComplaintTooShort, caution: true)],
        const Gap(16),
        FlowLabel(tr.buyComplaintDeal),
        TextField(key: const Key('complaint-deal'), controller: code, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(prefixText: '#')),
        const Gap(16),
        FlowLabel(tr.ckxLadderTitle),
        PaymentSteps(key: const Key('complaint-ladder'), steps: complaintLadder()),
      ],
    );
  }
}
