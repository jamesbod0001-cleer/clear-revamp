import 'dart:math';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _playbooks = {
  'Payment pending': tr.hiBankTransfersCanTakeUp,
  'Release timing': tr.fundsReleaseAsSoonAsThe,
  'Inspection reminder': tr.pleaseCheckYourItemNowWe,
  'Dispute timeline': tr.yourMoneyStaysLockedTheOther,
  'Refund timing': tr.refundsToBankTransferUssdOr,
  'How to cancel': tr.beforePaymentEitherOfYouCan,
  'Seller not delivering': tr.ifNothingIsSentByThe,
  'Why the fee wasn’t refunded': tr.ourPaymentProcessorKeepsThe2,
  'Payout name mismatch': tr.forYourSafetyPayoutsCanOnly,
  'Limit reached': tr.phoneOnlyAccountsCanTransactUp,
  'Signing up from abroad': tr.youDonTNeedANigerian,
  'Trusted person': tr.ifYouReAbroadAddA,
};

class SupportPage extends HookWidget {
  const SupportPage({super.key});
  @override
  Widget build(BuildContext context) {
    final status = useState('WAITING_HUMAN');
    final channel = useState('IN_APP');
    return PageScaffold(
      title: tr.supportInbox,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: 'IN_APP',
                    label: Text(tr.inAppSupport),
                    icon: const Icon(Icons.chat_bubble_outline),
                  ),
                  ButtonSegment(
                    value: 'WHATSAPP',
                    label: Text(tr.whatsappSupport),
                    icon: const Icon(Icons.forum_outlined),
                  ),
                  ButtonSegment(
                    value: 'QUESTIONS',
                    label: Text(tr.listingQuestionsTab),
                    icon: const Icon(Icons.help_outline),
                  ),
                  ButtonSegment(
                    value: 'SCAM',
                    label: Text(tr.scamReportsTab),
                    icon: const Icon(Icons.flag_outlined),
                  ),
                ],
                selected: {channel.value},
                onSelectionChanged: (s) => channel.value = s.first,
              ),
              if (channel.value == 'QUESTIONS' || channel.value == 'SCAM') const SizedBox.shrink() else if (MediaQuery.sizeOf(context).width < 600)
                SizedBox(
                  width: double.infinity,
                  child: DropdownButtonFormField<String>(
                    initialValue: status.value,
                    decoration: InputDecoration(
                      labelText: tr.supportQueueStatus,
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'WAITING_HUMAN',
                        child: Text(tr.waiting),
                      ),
                      DropdownMenuItem(
                        value: 'HUMAN',
                        child: Text(tr.mineTeam),
                      ),
                      DropdownMenuItem(
                        value: 'RESOLVED',
                        child: Text(tr.resolved),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) status.value = value;
                    },
                  ),
                )
              else
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'WAITING_HUMAN',
                      label: Text(tr.waiting),
                    ),
                    ButtonSegment(value: 'HUMAN', label: Text(tr.mineTeam)),
                    ButtonSegment(value: 'RESOLVED', label: Text(tr.resolved)),
                  ],
                  selected: {status.value},
                  onSelectionChanged: (s) => status.value = s.first,
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (channel.value == 'QUESTIONS') const Expanded(child: _ListingQuestions()) else if (channel.value == 'SCAM') const Expanded(child: _ScamReports()) else
          Expanded(
            child: AdminView(
              view: 'support',
              params: {'status': status.value, 'channel': channel.value},
              builder: (context, d, _) {
                final rows = List<Map>.from(d);
                if (rows.isEmpty)
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        channel.value == 'WHATSAPP'
                            ? tr.whatsappInboxEmpty
                            : tr.inboxZero,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                return Card(
                  child: ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final t = rows[i];
                      return ListTile(
                        onTap: () => context.go('/support/${t['id']}'),
                        leading: Icon(
                          t['channel'] == 'WHATSAPP'
                              ? Icons.forum_outlined
                              : Icons.chat_bubble_outline,
                        ),
                        title: Text(
                          '${t['subject'] ?? tr.conversation}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${t['assignedAdminName'] ?? tr.unassigned} · ${when(t['updatedAt'] ?? t['createdAt'])}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String _deliveryLabel(String? status) => switch (status) {
  'ACCEPTED' => tr.whatsappAccepted,
  'SENT' => tr.whatsappSent,
  'DELIVERED' => tr.whatsappDelivered,
  'READ' => tr.whatsappRead,
  'FAILED' => tr.whatsappFailed,
  'UNKNOWN' => tr.whatsappUnknown,
  _ => tr.whatsappPending,
};

class SupportThreadPage extends HookConsumerWidget {
  const SupportThreadPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pageContext = context;
    final c = useTextEditingController();
    useListenable(c);
    final sending = useState(false);
    final attempt = useRef<({String text, String requestId})?>(null);
    return PageScaffold(
      title: id.startsWith('wa_') ? tr.whatsappSupport : tr.conversation,
      actions: [
        IconButton(
          tooltip: tr.closeConversation,
          onPressed: () => context.go('/support'),
          icon: const Icon(Icons.close),
        ),
      ],
      child: AdminView(
        view: 'supportThread',
        params: {'id': id},
        builder: (context, d, refresh) {
          final t = Map<String, dynamic>.from(d['thread'] ?? {});
          final whatsapp = t['channel'] == 'WHATSAPP';
          final blocked = d['replyBlocked'] as String?;
          Future<void> send() async {
            final text = c.text.trim();
            if (text.isEmpty || sending.value || (whatsapp && blocked != null))
              return;
            if (attempt.value?.text != text) {
              final random = Random.secure();
              attempt.value = (
                text: text,
                requestId: List.generate(
                  16,
                  (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
                ).join(),
              );
            }
            sending.value = true;
            try {
              final ok =
                  await runAdminAction(pageContext, ref, 'support.reply', {
                    'threadId': id,
                    'text': text,
                    'resolve': false,
                    if (whatsapp) 'requestId': attempt.value!.requestId,
                  });
              if (!pageContext.mounted) return;
              if (ok) {
                c.clear();
                attempt.value = null;
              }
              refresh();
            } finally {
              if (pageContext.mounted) sending.value = false;
            }
          }

          Future<void> resolve() async {
            if (sending.value) return;
            sending.value = true;
            try {
              final ok = await runAdminAction(
                pageContext,
                ref,
                whatsapp ? 'support.resolve' : 'support.reply',
                {
                  'threadId': id,
                  if (!whatsapp)
                    'text': c.text.trim().isEmpty
                        ? tr.thisConversationHasBeenResolvedReply
                        : c.text.trim(),
                  'resolve': true,
                },
              );
              if (!pageContext.mounted) return;
              if (ok) {
                c.clear();
                refresh();
              }
            } finally {
              if (pageContext.mounted) sending.value = false;
            }
          }

          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Pill('${t['status'] ?? ''}', tone: toneFor(t['status'])),
              const SizedBox(height: 8),
              if (whatsapp) ...[
                SelectableText('${t['subject'] ?? tr.whatsappSupport}'),
                const SizedBox(height: 8),
                Text(tr.whatsappUnverifiedContact),
              ] else ...[
                TextButton(
                  onPressed: () => context.go('/risk/user/${t['userId']}'),
                  child: Text(tr.openUser),
                ),
                if (t['agreementId'] != null)
                  TextButton(
                    onPressed: () =>
                        context.go('/transactions/${t['agreementId']}'),
                    child: Text(tr.openTransaction),
                  ),
              ],
            ],
          );
          return LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 760;
              final conversation = Card(
                child: Column(
                  children: [
                    if (compact)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          icon: const Icon(Icons.info_outline),
                          label: Text(tr.context),
                          onPressed: () => showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => SafeArea(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: details,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (whatsapp)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          tr.whatsappReplyGuidance,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(12),
                        children: [
                          if (!whatsapp &&
                              (t['handoffSummary'] as String?)?.isNotEmpty ==
                                  true)
                            Card(
                              child: ListTile(
                                title: Text(tr.avaHandoffNote),
                                subtitle: Text(t['handoffSummary'] as String),
                              ),
                            ),
                          for (final m in List<Map>.from(d['messages'] ?? []))
                            Align(
                              alignment: m['sender'] == 'USER'
                                  ? Alignment.centerLeft
                                  : Alignment.centerRight,
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(12),
                                constraints: const BoxConstraints(
                                  maxWidth: 480,
                                ),
                                decoration: BoxDecoration(
                                  color: m['sender'] == 'USER'
                                      ? AppColors.surfaceSoft
                                      : m['sender'] == 'AI'
                                      ? AppColors.blueWash
                                      : AppColors.successLight,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${m['sender'] == 'AI' ? 'Ava' : m['senderName'] ?? m['sender']} · ${when(m['createdAt'])}',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.labelSmall,
                                    ),
                                    const SizedBox(height: 4),
                                    SelectableText('${m['text']}'),
                                    if (whatsapp && m['sender'] == 'ADMIN') ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        _deliveryLabel(m['deliveryStatus']),
                                        style: Theme.of(
                                          context,
                                        ).textTheme.labelSmall,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (t['status'] != 'RESOLVED')
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (blocked != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(blocked),
                              ),
                            TextField(
                              controller: c,
                              enabled: !sending.value && blocked == null,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: whatsapp ? 4096 : null,
                              decoration: InputDecoration(
                                hintText: tr.reply,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton(
                                  onPressed: sending.value ? null : resolve,
                                  child: Text(tr.resolve),
                                ),
                                FilledButton.icon(
                                  onPressed:
                                      sending.value ||
                                          c.text.trim().isEmpty ||
                                          blocked != null
                                      ? null
                                      : send,
                                  icon: sending.value
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.send_outlined),
                                  label: Text(tr.send),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
              if (compact) return conversation;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: conversation),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 280,
                    child: ListView(
                      children: [
                        Section(title: tr.context, child: details),
                        if (!whatsapp) ...[
                          const SizedBox(height: 12),
                          Section(
                            title: tr.playbooks,
                            child: Column(
                              children: [
                                for (final e in _playbooks.entries)
                                  ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(e.key),
                                    trailing: const Icon(
                                      Icons.north_west,
                                      size: 16,
                                    ),
                                    onTap: () {
                                      if (!sending.value) c.text = e.value;
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}


/// Questions buyers asked on listings. Support can hide one (and its answer) from the shop page.
class _ListingQuestions extends ConsumerWidget {
  const _ListingQuestions();
  @override
  Widget build(BuildContext context, WidgetRef ref) => AdminView(
        view: 'listingQuestions',
        builder: (context, d, refresh) {
          final rows = List<Map>.from(d);
          if (rows.isEmpty) return Center(child: Text(tr.noListingQuestions));
          return Card(
            child: ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final q = rows[i];
                final hidden = q['hidden'] == true;
                return ListTile(
                  title: Text('${q['question']}'),
                  subtitle: Text('${q['listingTitle']} · ${q['answer'] ?? tr.notAnsweredYet} · ${when(q['createdAt'])}'),
                  trailing: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (hidden) Pill(tr.questionHidden, tone: PillTone.warn),
                    TextButton(
                      onPressed: () async {
                        if (await runAdminAction(context, ref, 'question.hide', {'id': q['id'], 'hidden': !hidden}, confirmText: hidden ? null : tr.hideQuestionConfirm)) refresh();
                      },
                      child: Text(hidden ? tr.showQuestion : tr.hideQuestion),
                    ),
                  ]),
                );
              },
            ),
          );
        },
      );
}


/// Scam shield reports. Support removes false or abusive ones so they stop counting.
class _ScamReports extends ConsumerWidget {
  const _ScamReports();
  @override
  Widget build(BuildContext context, WidgetRef ref) => AdminView(
        view: 'scamReports',
        builder: (context, d, refresh) {
          final rows = List<Map>.from(d);
          if (rows.isEmpty) return Center(child: Text(tr.noScamReports));
          return Card(
            child: ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final r = rows[i];
                final removed = r['removed'] == true;
                return ListTile(
                  title: Text('${r['subject']}'),
                  subtitle: Text('${r['note'] ?? '—'} · ${when(r['createdAt'])}'),
                  trailing: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (removed) Pill(tr.reportRemoved, tone: PillTone.neutral),
                    TextButton(
                      onPressed: () async {
                        if (await runAdminAction(context, ref, 'scamReport.remove', {'id': r['id'], 'removed': !removed}, confirmText: removed ? null : tr.removeReportConfirm)) refresh();
                      },
                      child: Text(removed ? tr.restoreReport : tr.removeReport),
                    ),
                  ]),
                );
              },
            ),
          );
        },
      );
}
