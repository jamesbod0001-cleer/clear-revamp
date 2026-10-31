import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

const disputeReasons = {
  'item_not_received': 'Item not received',
  'not_as_described': 'Not as described',
  'damaged': 'Arrived damaged',
  'work_not_done': 'Work not completed',
  'seller_unresponsive': 'Other side not responding',
  'buyer_unresponsive': 'Buyer won’t confirm',
  'other': 'Something else',
};

/// Route: DisputeRoute (/agreements/details/:id/dispute). Open → respond (48h) → evidence + messages → Cleer decides.
class DisputeScreen extends HookConsumerWidget {
  const DisputeScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(agreementDisputeCaseProvider(agreementId));
    final me = ref.watch(userProfileProvider).value;
    final agreement = ref.watch(agreementDetailsProvider(agreementId)).value;
    final ctl = ref.read(agreementDisputeCaseProvider(agreementId).notifier);

    Future<void> run(String a, Map<String, dynamic> p, [String? ok]) async {
      try {
        await ctl.run(a, p);
        if (ok != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(title: const Text('Dispute'), backgroundColor: const Color(0xFFF6F7F9)),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(failureText(e))),
        data: (v) {
          final d = v.dispute;
          if (d == null || !d.isOpen && d.status != 'RESOLVED') return _OpenForm(isBuyer: agreement?.sender?.id == me?.id, onSubmit: (reason, text) => run('open', {'reason': reason, 'description': text}, 'Dispute opened · funds are frozen in escrow'));
          final iAmRespondent = d.respondentId == me?.id;
          final awaitingMe = iAmRespondent && d.stage == 'AWAITING_RESPONSE';
          return Column(children: [
            Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
              _StatusCard(d: d, awaitingMe: awaitingMe),
              if (awaitingMe) ...[
                const Gap(12),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => _respond(context, accept: true, onSend: (b) => run('respond', {'accept': true, 'body': b}, 'Thanks — resolved')), child: Text(agreement?.recipient?.id == me?.id ? 'Accept & refund' : 'Accept'))),
                  const Gap(8),
                  Expanded(child: FilledButton(onPressed: () => _respond(context, accept: false, onSend: (b) => run('respond', {'accept': false, 'body': b}, 'Sent · Cleer will review both sides')), child: const Text('Give my side'))),
                ]),
              ],
              if (d.raisedById == me?.id && d.isOpen) TextButton(onPressed: () => run('withdraw', {}, 'Dispute withdrawn'), child: const Text('Withdraw dispute')),
              const Gap(16),
              Row(children: [
                Text('Evidence', style: context.typo.titleMedium),
                const Spacer(),
                if (d.isOpen) TextButton.icon(onPressed: () => _addEvidence(context, ref, run), icon: const Icon(Icons.add), label: const Text('Add')),
              ]),
              if (v.evidence.isEmpty) Text('No evidence yet. Photos, videos, receipts and screenshots help Cleer decide fairly.', style: context.typo.bodySmall),
              for (final e in v.evidence)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: PhosphorIcon(switch (e.kind) { 'VIDEO' => PhosphorIcons.videoCamera(), 'DOCUMENT' => PhosphorIcons.fileText(), 'DELIVERY_PROOF' => PhosphorIcons.truck(), _ => PhosphorIcons.image() }),
                  title: Text(e.note ?? e.kind.toLowerCase()),
                  subtitle: Text('${e.side == 'SYSTEM' ? 'Cleer delivery record' : e.side.toLowerCase()} · ${DateFormat('d MMM, h:mm a').format(e.createdAt)}'),
                  trailing: e.key != null ? SizedBox(width: 64, child: ProofThumbs(keys: [e.key!])) : null,
                ),
              const Gap(16),
              Text('Messages', style: context.typo.titleMedium),
              const Gap(8),
              for (final m in v.messages) _Bubble(m: m, mine: m.senderId == me?.id),
            ])),
            if (d.isOpen) _Composer(onSend: (t) => run('message', {'body': t})),
          ]);
        },
      ),
    );
  }

  Future<void> _addEvidence(BuildContext context, WidgetRef ref, Future<void> Function(String, Map<String, dynamic>, [String?]) run) async {
    final kind = await showModalBottomSheet<String>(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Photos'), onTap: () => Navigator.pop(c, 'PHOTO')),
          ListTile(leading: const Icon(Icons.description_outlined), title: const Text('Document or screenshot'), onTap: () => Navigator.pop(c, 'DOCUMENT')),
        ])));
    if (kind == null || !context.mounted) return;
    final note = await _ask(context, 'What does this show?');
    if (kind == 'PHOTO') {
      final keys = await pickAndUploadPhotos(context, ref, scope: 'evidence');
      for (final k in keys ?? const <String>[]) { await run('evidence', {'kind': 'PHOTO', 'key': k, 'note': note}); }
    } else {
      final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'], withData: true);
      if (res == null) return;
      final key = await ref.uploadProof(res.files.single.xFile, folder: 'disputes', scope: agreementId);
      await run('evidence', {'kind': 'DOCUMENT', 'key': key, 'note': note}, 'Evidence added');
    }
  }

  Future<String?> _ask(BuildContext context, String title) {
    final c = TextEditingController();
    return showDialog<String>(context: context, builder: (d) => AlertDialog(
          title: Text(title), content: TextField(controller: c, autofocus: true, maxLines: 2),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Skip')), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim().isEmpty ? null : c.text.trim()), child: const Text('OK'))],
        ));
  }

  void _respond(BuildContext context, {required bool accept, required Future<void> Function(String) onSend}) async {
    final b = await _ask(context, accept ? 'Anything to add? (optional)' : 'Your side of the story');
    if (!accept && (b == null || b.isEmpty)) return;
    await onSend(b ?? '');
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.d, required this.awaitingMe});
  final DisputeCase d;
  final bool awaitingMe;
  @override
  Widget build(BuildContext context) {
    final (title, body) = switch (d.stage) {
      'AWAITING_RESPONSE' => (awaitingMe ? 'Your response is needed' : 'Waiting for the other side', 'They have until ${d.respondBy != null ? DateFormat('EEE d MMM, h:mm a').format(d.respondBy!) : '48 hours'} to respond. After that, Cleer decides on the evidence available.'),
      'AWAITING_INFO' => ('Cleer asked for more information', 'Reply below or add evidence so we can decide.'),
      'IN_REVIEW' => ('Cleer is reviewing', 'A resolution specialist is looking at both sides. Most cases are decided within 3 working days.'),
      _ => ('Decided', switch (d.decision) { 'REFUND_BUYER' => 'The buyer is being refunded.', 'RELEASE_TO_SELLER' => 'Funds are being released to the seller.', 'SPLIT' => 'Funds are being split between both sides.', _ => d.decisionNote ?? '' }),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: awaitingMe ? context.color.secondary : context.color.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.color.outline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(disputeReasons[d.reason] ?? d.reason, style: context.typo.labelMedium.copyWith(color: awaitingMe ? context.color.white : context.color.grey800)),
        const Gap(4),
        Text(title, style: context.typo.titleMedium.copyWith(color: awaitingMe ? context.color.white : null)),
        const Gap(4),
        Text(body, style: context.typo.bodySmall.copyWith(color: awaitingMe ? context.color.white : context.color.grey800)),
        if (d.isOpen) ...[const Gap(8), Text('Funds stay frozen in escrow until this is resolved.', style: context.typo.bodySmall.copyWith(color: awaitingMe ? context.color.white : context.color.primary, fontWeight: FontWeight.w600))],
      ]),
    );
  }
}

class _OpenForm extends HookWidget {
  const _OpenForm({required this.isBuyer, required this.onSubmit});
  final bool isBuyer;
  final Future<void> Function(String reason, String text) onSubmit;
  @override
  Widget build(BuildContext context) {
    final reason = useState<String?>(null);
    final text = useTextEditingController();
    final busy = useState(false);
    useListenable(text);
    final options = disputeReasons.entries.where((e) => isBuyer ? e.key != 'buyer_unresponsive' : !{'item_not_received', 'not_as_described', 'damaged'}.contains(e.key));
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('What went wrong?', style: context.typo.headlineSmall),
      const Gap(6),
      Text('Opening a dispute freezes the funds. Try the chat first — most issues are solved in minutes.', style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
      const Gap(16),
      for (final e in options) RadioListTile<String>(contentPadding: EdgeInsets.zero, value: e.key, groupValue: reason.value, onChanged: (v) => reason.value = v, title: Text(e.value)),
      const Gap(8),
      TextField(controller: text, maxLines: 4, decoration: const InputDecoration(hintText: 'Describe what happened (at least 20 characters)')),
      const Gap(16),
      FilledButton(onPressed: reason.value != null && text.text.trim().length >= 20 && !busy.value ? () async { busy.value = true; await onSubmit(reason.value!, text.text.trim()); busy.value = false; } : null, child: const Text('Open dispute')),
    ]);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, required this.mine});
  final DisputeMessageItem m;
  final bool mine;
  @override
  Widget build(BuildContext context) {
    final admin = m.senderRole == 'ADMIN';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12), constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(color: admin ? const Color(0xFFF1F4FF) : mine ? context.color.secondary : context.color.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.color.outline)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!mine) Text(admin ? (m.senderName ?? 'Cleer') : m.senderRole.toLowerCase(), style: context.typo.labelSmall),
          Text(m.body, style: context.typo.bodyMedium.copyWith(color: mine && !admin ? context.color.white : null)),
        ]),
      ),
    );
  }
}

class _Composer extends HookWidget {
  const _Composer({required this.onSend});
  final Future<void> Function(String) onSend;
  @override
  Widget build(BuildContext context) {
    final c = useTextEditingController();
    useListenable(c);
    return SafeArea(top: false, child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Row(children: [
        Expanded(child: TextField(controller: c, minLines: 1, maxLines: 4, decoration: const InputDecoration(hintText: 'Message'))),
        IconButton.filled(onPressed: c.text.trim().isEmpty ? null : () async { final t = c.text.trim(); c.clear(); await onSend(t); }, icon: const Icon(Icons.send)),
      ]),
    ));
  }
}
