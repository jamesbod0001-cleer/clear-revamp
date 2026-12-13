import 'dart:math';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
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

const _gap = SizedBox(height: 12);

// Words for codes that labels.dart has no entry for.
const _threadStatus = {'AI': 'With Ava, the AI assistant', 'HUMAN': 'With staff', 'RESOLVED': 'Resolved'};
String _statusName(Object? code) => _threadStatus['$code'] ?? statusWords(code);
PillTone _statusTone(Object? code) => switch ('$code') { 'WAITING_HUMAN' => PillTone.warn, 'HUMAN' => PillTone.info, 'RESOLVED' => PillTone.good, _ => PillTone.neutral };
const _senders = {'USER': 'Customer', 'ADMIN': 'Cleer staff', 'SYSTEM': 'Cleer', 'AI': 'Ava'};

/// "12 min", "3 h", "2 days": how long ago something happened.
String _ago(Object? iso) {
  final at = DateTime.tryParse('${iso ?? ''}');
  if (at == null) return '—';
  final d = DateTime.now().difference(at);
  if (d.inMinutes < 1) return 'under a minute';
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  if (d.inHours < 48) return '${d.inHours} h';
  return '${d.inDays} days';
}

bool _olderThanAnHour(Map t) {
  final at = DateTime.tryParse('${t['updatedAt'] ?? t['createdAt'] ?? ''}');
  return at != null && DateTime.now().difference(at).inMinutes >= 60;
}

/// A level as staff read it: "Gold", "Platinum".
String _levelName(Object? level) => switch (level) { 'PLATINUM' => tr.levelPlatinum, 'GOLD' => tr.levelGold, 'SILVER' => tr.levelSilver, 'BRONZE' => tr.levelBronze, _ => '' };

class SupportPage extends HookConsumerWidget {
  const SupportPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = useState('WAITING_HUMAN');
    final channel = useState('IN_APP');
    final conversations = channel.value == 'IN_APP' || channel.value == 'WHATSAPP';
    // The two open queues are loaded for the counts; the one being shown reuses the same request.
    List<Map>? queue(String s) {
      if (!conversations) return null;
      final v = ref.watch(viewProvider(vk('support', {'status': s, 'channel': channel.value}))).value;
      return v == null ? null : List<Map>.from(v);
    }

    final waiting = queue('WAITING_HUMAN'), handled = queue('HUMAN');
    final late = waiting?.where(_olderThanAnHour).length;
    String n(int? v) => v == null ? '—' : '$v';
    return PageScaffold(
      title: tr.supportInbox,
      subtitle: 'Customer messages that need a person. Open one to read it and reply.',
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: KitSwitch<String>(
              options: {'IN_APP': 'In the app', 'WHATSAPP': tr.whatsappSupport, 'QUESTIONS': 'Questions on listings', 'SCAM': tr.scamReportsTab},
              value: channel.value,
              onChanged: (v) => channel.value = v,
            ),
          ),
          _gap,
          if (channel.value == 'QUESTIONS') const _ListingQuestions() else if (channel.value == 'SCAM') const _ScamReports() else ...[
            KitRow(perRow: 3, children: [
              KitStat(label: 'Waiting for staff', value: n(waiting?.length), hint: 'No one has replied yet', icon: Icons.mark_chat_unread_outlined,
                  tone: (waiting?.length ?? 0) > 0 ? PillTone.warn : PillTone.neutral, selected: status.value == 'WAITING_HUMAN', onTap: () => status.value = 'WAITING_HUMAN'),
              KitStat(label: 'With staff', value: n(handled?.length), hint: 'A staff member is on it', icon: Icons.support_agent,
                  tone: PillTone.info, selected: status.value == 'HUMAN', onTap: () => status.value = 'HUMAN'),
              KitStat(label: 'Waiting over 1 hour', value: n(late), hint: (late ?? 0) > 0 ? 'Answer these first' : 'No one has waited long', icon: Icons.timer_outlined,
                  tone: (late ?? 0) > 0 ? PillTone.bad : PillTone.good, onTap: () => status.value = 'WAITING_HUMAN'),
            ]),
            _gap,
            Align(
              alignment: Alignment.centerLeft,
              child: KitSwitch<String>(
                options: const {'WAITING_HUMAN': 'Waiting for staff', 'HUMAN': 'With staff', 'RESOLVED': 'Resolved'},
                counts: {'WAITING_HUMAN': waiting?.length ?? 0, 'HUMAN': handled?.length ?? 0},
                value: status.value,
                onChanged: (v) => status.value = v,
              ),
            ),
            _gap,
            KitTile(
              title: switch (status.value) { 'WAITING_HUMAN' => 'Waiting for staff', 'HUMAN' => 'With staff', _ => 'Resolved' },
              help: switch (status.value) {
                'WAITING_HUMAN' => 'These customers asked for a person and no one has replied yet. The one waiting longest needs you most.',
                'HUMAN' => 'A staff member has replied. Open one to carry on or to close it.',
                _ => 'Closed conversations, kept for the record.',
              },
              child: _InboxTable(status: status.value, channel: channel.value),
            ),
          ],
        ],
      ),
    );
  }
}

class _InboxTable extends StatelessWidget {
  const _InboxTable({required this.status, required this.channel});
  final String status, channel;
  @override
  Widget build(BuildContext context) => AdminView(
        view: 'support',
        params: {'status': status, 'channel': channel},
        builder: (context, d, _) {
          final rows = List<Map>.from(d);
          if (rows.isEmpty) {
            return KitEmpty(
              channel == 'WHATSAPP'
                  ? tr.whatsappInboxEmpty
                  : switch (status) { 'WAITING_HUMAN' => 'No one is waiting for staff.', 'HUMAN' => 'No conversations are with staff right now.', _ => 'No resolved conversations yet.' },
              good: status != 'RESOLVED' && channel != 'WHATSAPP',
              icon: status != 'RESOLVED' && channel != 'WHATSAPP' ? Icons.check_circle_outline : Icons.inbox_outlined,
            );
          }
          return KitTable(
            columns: const ['What it is about', 'Handled by', 'Status', 'Last message'],
            flex: const [6, 3, 3, 3],
            rows: [
              for (final t in rows)
                KitTableRow([
                  KitTable.cell('${t['subject'] ?? tr.conversation}', strong: true),
                  KitTable.cell('${t['assignedAdminName'] ?? 'No one yet'}', muted: t['assignedAdminName'] == null),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    Pill(_statusName(t['status']), tone: _statusTone(t['status'])),
                    if (t['priority'] == true) Pill(tr.supportPriority(_levelName(t['level'])), tone: PillTone.info),
                    if (t['status'] == 'WAITING_HUMAN' && _olderThanAnHour(t)) const Pill('Over 1 hour', tone: PillTone.bad),
                  ]),
                  KitTable.cell('${_ago(t['updatedAt'] ?? t['createdAt'])} ago · ${when(t['updatedAt'] ?? t['createdAt'])}', muted: true),
                ], onTap: () => context.go('/support/${t['id']}')),
            ],
          );
        },
      );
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

BoxDecoration get _box => BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: kitLine));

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
      title: id.startsWith('wa_') ? 'WhatsApp conversation' : tr.conversation,
      subtitle: 'Read what the customer wrote, reply, and resolve the conversation when it is sorted.',
      actions: [
        TextButton.icon(
          onPressed: () => context.go('/support'),
          icon: const Icon(Icons.arrow_back, size: 18),
          label: Text(tr.backToTheInbox),
        ),
      ],
      child: AdminView(
        view: 'supportThread',
        params: {'id': id},
        builder: (context, d, refresh) {
          final t = Map<String, dynamic>.from(d['thread'] ?? {});
          final messages = List<Map>.from(d['messages'] ?? []);
          final whatsapp = t['channel'] == 'WHATSAPP';
          final blocked = d['replyBlocked'] as String?;
          final resolved = t['status'] == 'RESOLVED';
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

          final lastSender = messages.isEmpty ? null : messages.last['sender'];
          final lastActivity = t['lastInboundAt'] ?? t['updatedAt'] ?? t['createdAt'] ?? (messages.isEmpty ? null : messages.last['createdAt']);
          final customerWaiting = !resolved && (t['status'] == 'WAITING_HUMAN' || lastSender == 'USER');
          final next = resolved
              ? const KitBanner('This conversation is resolved. Nothing more to do.', tone: PillTone.good)
              : customerWaiting
                  ? const KitBanner('The customer is waiting for a reply from staff.', tone: PillTone.warn, icon: Icons.mark_chat_unread_outlined)
                  : t['status'] == 'AI'
                      ? const KitBanner('Ava, the AI assistant, is answering this customer. Reply only if a person is needed.')
                      : const KitBanner('Staff replied last. Wait for the customer, or resolve the conversation if nothing more is needed.');

          // Who this is and how long they have waited.
          Widget header({VoidCallback? onDetails}) => Container(
                decoration: _box,
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  KitIcon(whatsapp ? Icons.forum_outlined : Icons.chat_bubble_outline, tone: _statusTone(t['status'])),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text('${t['subject'] ?? (whatsapp ? tr.whatsappSupport : tr.conversation)}', maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kitInk)),
                    const SizedBox(height: 4),
                    Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Pill(_statusName(t['status']), tone: _statusTone(t['status'])),
                      if (lastActivity != null)
                        Text(customerWaiting ? 'Waiting ${_ago(lastActivity)}' : 'Last activity ${_ago(lastActivity)} ago', style: const TextStyle(fontSize: 12.5, color: kitMuted)),
                    ]),
                  ])),
                  if (onDetails != null) TextButton.icon(onPressed: onDetails, icon: const Icon(Icons.info_outline, size: 18), label: Text(tr.details)),
                ]),
              );

          // Facts, links and ready-made replies. Beside the conversation on a wide screen, in a sheet on a phone.
          List<Widget> details(VoidCallback done) => [
                KitTile(
                  title: 'About this conversation',
                  help: 'Where it came from and who is handling it.',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    KitFacts(labelWidth: 110, [
                      ('Came through', KitFacts.text(whatsapp ? 'WhatsApp' : 'Chat in the Cleer app')),
                      ('Status', Align(alignment: Alignment.centerLeft, child: Pill(_statusName(t['status']), tone: _statusTone(t['status'])))),
                      if (whatsapp) ('Contact', SelectableText('${t['subject'] ?? tr.whatsappSupport}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: kitInk))),
                      ('Handled by', KitFacts.text('${t['assignedAdminName'] ?? 'No one yet'}')),
                      if (t['createdAt'] != null) ('Started', KitFacts.text(when(t['createdAt']))),
                      if (t['lastInboundAt'] != null) ('Customer last wrote', KitFacts.text(when(t['lastInboundAt']))),
                    ]),
                    if (whatsapp) ...[_gap, KitBanner(tr.whatsappUnverifiedContact, tone: PillTone.warn)],
                  ]),
                ),
                if (!whatsapp) ...[
                  _gap,
                  KitTile(
                    title: 'What you can do',
                    help: 'Look things up before you answer.',
                    child: Column(children: [
                      KitAction(
                        title: 'See the customer',
                        text: 'Their account, ID checks and deals.',
                        button: 'Open profile',
                        onPressed: () { done(); context.go('/risk/user/${t['userId']}'); },
                      ),
                      if (t['agreementId'] != null)
                        KitAction(
                          title: 'See the deal',
                          text: 'The deal this conversation is about.',
                          button: 'Open deal',
                          onPressed: () { done(); context.go('/transactions/${t['agreementId']}'); },
                        ),
                    ]),
                  ),
                  if (!resolved) ...[
                    _gap,
                    KitTile(
                      title: 'Ready-made replies',
                      help: 'Choose one to put it in the reply box. Read and edit it before you send.',
                      child: Column(children: [
                        for (final e in _playbooks.entries)
                          InkWell(
                            onTap: () {
                              if (!sending.value) c.text = e.value;
                              done();
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: const BoxDecoration(border: Border(top: BorderSide(color: kitLine))),
                              child: Row(children: [
                                Expanded(child: Text(e.key, style: const TextStyle(fontSize: 13.5, color: kitInk))),
                                const Icon(Icons.north_west, size: 16, color: kitMuted),
                              ]),
                            ),
                          ),
                      ]),
                    ),
                  ],
                ],
              ];

          final replyBox = Container(
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: kitLine))),
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (blocked != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: KitBanner(blocked, tone: PillTone.warn)),
                TextField(
                  controller: c,
                  enabled: !sending.value && blocked == null,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: whatsapp ? 4096 : null,
                  decoration: const InputDecoration(
                    labelText: 'Your reply to the customer',
                    hintText: 'Write your reply…',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Text(
                        whatsapp
                            ? 'Send keeps the conversation open. Resolve closes it without sending a message.'
                            : 'Send keeps the conversation open. Resolve sends your reply (or a standard closing note) and closes it.',
                        style: const TextStyle(fontSize: 12.5, color: kitMuted, height: 1.35),
                      ),
                    ),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      OutlinedButton(
                        onPressed: sending.value ? null : resolve,
                        child: Text(tr.resolve),
                      ),
                      FilledButton.icon(
                        onPressed: sending.value || c.text.trim().isEmpty || blocked != null ? null : send,
                        icon: sending.value
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.send_outlined),
                        label: Text(tr.send),
                      ),
                    ]),
                  ],
                ),
              ],
            ),
          );

          return LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 760;
              void openDetails() => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: kitCanvas,
                    builder: (sheet) => SafeArea(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.85),
                        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: details(() => Navigator.pop(sheet))),
                      ),
                    ),
                  );
              final conversation = Container(
                decoration: _box,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Expanded(
                      child: _Messages(
                        messages: messages,
                        whatsapp: whatsapp,
                        top: [
                          next,
                          if (whatsapp) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr.whatsappReplyGuidance, style: const TextStyle(fontSize: 12.5, color: kitMuted, height: 1.35))),
                          if (!whatsapp && (t['handoffSummary'] as String?)?.isNotEmpty == true)
                            Container(
                              margin: const EdgeInsets.only(top: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(color: AppColors.blueWash, borderRadius: BorderRadius.circular(8)),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(tr.avasNoteForYou, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kitMuted)),
                                const SizedBox(height: 2),
                                Text(t['handoffSummary'] as String, style: const TextStyle(fontSize: 13.5, color: kitInk, height: 1.35)),
                              ]),
                            ),
                        ],
                      ),
                    ),
                    if (!resolved) replyBox,
                  ],
                ),
              );
              if (compact) return Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(children: [header(onDetails: openDetails), const SizedBox(height: 8), Expanded(child: conversation)]));
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(children: [header(), _gap, Expanded(child: conversation)])),
                    const SizedBox(width: 12),
                    SizedBox(width: 360, child: ListView(children: details(() {}))),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// The conversation: the customer on the left, Cleer (staff and Ava) on the right, newest at the bottom.
class _Messages extends HookWidget {
  const _Messages({required this.messages, required this.whatsapp, required this.top});
  final List<Map> messages;
  final bool whatsapp;
  final List<Widget> top;
  @override
  Widget build(BuildContext context) {
    final scroll = useScrollController();
    // Start at the newest message, and follow new ones as they arrive.
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
      });
      return null;
    }, [messages.length]);
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.all(12),
      children: [
        ...top,
        const SizedBox(height: 12),
        if (messages.isEmpty) const KitEmpty('No messages yet.', good: false, icon: Icons.chat_bubble_outline),
        for (final m in messages)
          if (m['sender'] == 'SYSTEM')
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('${m['text']} · ${when(m['createdAt'])}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: kitMuted)),
            )
          else
            Align(
              alignment: m['sender'] == 'USER' ? Alignment.centerLeft : Alignment.centerRight,
              child: Container(
                // The gap on the far side makes left and right easy to tell apart on a phone.
                margin: EdgeInsets.only(bottom: 10, left: m['sender'] == 'USER' ? 0 : 36, right: m['sender'] == 'USER' ? 36 : 0),
                padding: const EdgeInsets.all(12),
                constraints: const BoxConstraints(maxWidth: 516),
                decoration: BoxDecoration(
                  color: m['sender'] == 'USER' ? AppColors.surfaceSoft : m['sender'] == 'AI' ? AppColors.blueWash : AppColors.successLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${m['sender'] == 'AI' ? 'Ava (AI assistant)' : m['senderName'] ?? _senders['${m['sender']}'] ?? codeWords(m['sender'])} · ${when(m['createdAt'])}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: kitMuted),
                    ),
                    const SizedBox(height: 4),
                    SelectableText('${m['text']}', style: const TextStyle(fontSize: 14, color: kitInk, height: 1.35)),
                    if (whatsapp && m['sender'] == 'ADMIN') ...[
                      const SizedBox(height: 6),
                      Text(_deliveryLabel(m['deliveryStatus']), style: const TextStyle(fontSize: 11.5, color: kitMuted)),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

Widget _rowButton(String label, VoidCallback onPressed) => Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: onPressed, child: Text(label)));

/// Questions buyers asked on listings. Support can hide one (and its answer) from the shop page.
class _ListingQuestions extends ConsumerWidget {
  const _ListingQuestions();
  @override
  Widget build(BuildContext context, WidgetRef ref) => AdminView(
        view: 'listingQuestions',
        builder: (context, d, refresh) {
          final rows = List<Map>.from(d);
          return Column(children: [
            KitRow(perRow: 3, children: [
              KitStat(label: 'Questions', value: '${rows.length}', hint: 'Most recent on listings', icon: Icons.help_outline),
              KitStat(label: 'Not answered yet', value: '${rows.where((q) => q['answer'] == null).length}', hint: 'The seller has not replied', icon: Icons.hourglass_empty, tone: PillTone.warn),
              KitStat(label: 'Hidden by staff', value: '${rows.where((q) => q['hidden'] == true).length}', hint: 'Not shown on the shop page', icon: Icons.visibility_off_outlined),
            ]),
            _gap,
            KitTile(
              title: 'Questions on listings',
              help: 'Buyers ask these in public on a seller’s listing. Hide one if it is abusive, a scam or shares private details; its answer is hidden too.',
              child: KitTable(
                columns: const ['Question', 'Listing', 'Seller’s answer', 'Asked', 'Shown?', ''],
                flex: const [5, 3, 4, 2, 2, 2],
                empty: tr.noListingQuestions,
                rows: [
                  for (final q in rows)
                    KitTableRow([
                      KitTable.cell('${q['question']}', strong: true, lines: 4),
                      KitTable.cell('${q['listingTitle']}'),
                      KitTable.cell('${q['answer'] ?? tr.notAnsweredYet}', muted: q['answer'] == null, lines: 4),
                      KitTable.cell(when(q['createdAt']), muted: true),
                      q['hidden'] == true ? Pill(tr.questionHidden, tone: PillTone.warn) : const Pill('Shown', tone: PillTone.good),
                      _rowButton(q['hidden'] == true ? tr.showQuestion : tr.hideQuestion, () async {
                        final hidden = q['hidden'] == true;
                        if (await runAdminAction(context, ref, 'question.hide', {'id': q['id'], 'hidden': !hidden}, confirmText: hidden ? null : tr.hideQuestionConfirm)) refresh();
                      }),
                    ]),
                ],
              ),
            ),
          ]);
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
          final removedCount = rows.where((r) => r['removed'] == true).length;
          return Column(children: [
            KitRow(perRow: 3, children: [
              KitStat(label: 'Reports', value: '${rows.length}', hint: 'Most recent', icon: Icons.flag_outlined),
              KitStat(label: 'Counting', value: '${rows.length - removedCount}', hint: 'Warn other customers', icon: Icons.shield_outlined, tone: PillTone.warn),
              KitStat(label: 'Removed by staff', value: '$removedCount', hint: 'No longer count', icon: Icons.remove_circle_outline),
            ]),
            _gap,
            KitTile(
              title: 'Scam reports',
              help: 'Customers report phone numbers, accounts or links they think are scams. Remove a report that is false or abusive so it stops counting against the person reported.',
              child: KitTable(
                columns: const ['Who or what was reported', 'Kind', 'What the reporter said', 'Reported', 'Status', ''],
                flex: const [4, 2, 5, 2, 2, 2],
                empty: tr.noScamReports,
                rows: [
                  for (final r in rows)
                    KitTableRow([
                      KitTable.cell('${r['subject']}', strong: true),
                      KitTable.cell(codeWords(r['type']), muted: true),
                      KitTable.cell('${r['note'] ?? 'No note'}', muted: r['note'] == null, lines: 4),
                      KitTable.cell(when(r['createdAt']), muted: true),
                      r['removed'] == true ? Pill(tr.reportRemoved, tone: PillTone.neutral) : const Pill('Counting', tone: PillTone.warn),
                      _rowButton(r['removed'] == true ? tr.restoreReport : tr.removeReport, () async {
                        final removed = r['removed'] == true;
                        if (await runAdminAction(context, ref, 'scamReport.remove', {'id': r['id'], 'removed': !removed}, confirmText: removed ? null : tr.removeReportConfirm)) refresh();
                      }),
                    ]),
                ],
              ),
            ),
          ]);
        },
      );
}
