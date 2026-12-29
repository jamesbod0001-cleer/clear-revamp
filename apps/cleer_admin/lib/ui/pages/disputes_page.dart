import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/dispute_copilot.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
const _gap = SizedBox(height: 12);

// Words for codes that labels.dart has no entry for.
const _stages = {'IN_REVIEW': 'Ready to decide', 'DECIDED': 'Decided'};
String _stageName(Object? code) => _stages['$code'] ?? statusWords(code);
PillTone _stageTone(Object? code) => switch ('$code') { 'IN_REVIEW' => PillTone.info, 'DECIDED' => PillTone.good, _ => toneFor('$code') };
const _reasons = {'booking_no_show': 'Booking no-show', 'identity_mismatch': 'Not the phone/car the seller listed (IMEI/VIN doesn\'t match)'};
/// Reasons typed by a customer are shown as written; codes are turned into words.
String _reasonName(Object? reason) {
  final r = '${reason ?? ''}';
  return _reasons[r] ?? (RegExp(r'^[A-Za-z0-9]+(_[A-Za-z0-9]+)+$|^[A-Z0-9]+$').hasMatch(r) ? codeWords(r) : r.isEmpty ? 'Dispute' : r);
}
/// The seller's recorded IMEI or VIN and the buyer's check of it, as fact rows. Nothing when no number was added.
List<(String, Widget)> itemIdentityFacts(Map<String, dynamic> identity) {
  final vin = identity['kind'] == 'VIN';
  final number = [identity['value'], identity['value2']].where((v) => v != null && '$v'.isNotEmpty).join(' / ');
  final check = identity['buyerCheck'];
  return [
    (vin ? 'VIN (seller)' : 'IMEI (seller)', SelectableText('$number · added ${when(identity['enteredAt'] as String?)}', style: const TextStyle(fontSize: 13.5, color: kitInk))),
    ('Buyer\'s check', check == 'MISMATCH'
        ? const Align(alignment: Alignment.centerLeft, child: Pill('Doesn\'t match', tone: PillTone.bad))
        : check == 'MATCHES'
            ? const Align(alignment: Alignment.centerLeft, child: Pill('Matches', tone: PillTone.good))
            : KitFacts.text('Not checked yet')),
  ];
}
const _decisions = {'RELEASE_TO_SELLER': 'Money released to the seller', 'REFUND_BUYER': 'Buyer refunded', 'SPLIT': 'Money split between buyer and seller'};
const _sides = {'BUYER': 'Buyer', 'SELLER': 'Seller', 'ADMIN': 'Cleer staff', 'SYSTEM': 'Cleer (automatic)'};
String _sideName(Object? code) => _sides['$code'] ?? codeWords(code);
PillTone _sideTone(Object? code) => code == 'BUYER' ? PillTone.info : code == 'SELLER' ? PillTone.good : PillTone.neutral;
const _kinds = {'PHOTO': 'Photo', 'VIDEO': 'Video', 'DOCUMENT': 'Document', 'CHAT_EXPORT': 'Chat history', 'DELIVERY_PROOF': 'Delivery proof', 'NOTE': 'Written note'};
const _sources = {'COURIER_API': 'Courier company', 'RIDER_USSD': 'Rider, by phone code', 'RIDER_SMS': 'Rider, by text message', 'RIDER_VOICE': 'Rider, by phone call', 'RIDER_WEB': 'Rider, by web link', 'RIDER_WHATSAPP': 'Rider, on WhatsApp',
  'SELLER_APP': 'Seller', 'BUYER_APP': 'Buyer', 'PARK_OFFICE': 'Bus park office', 'TRUSTED_PERSON': 'Trusted person', 'SYSTEM': 'Cleer (automatic)', 'ADMIN': 'Cleer staff'};

/// "12 min", "3 h", "2 days": the time between now and [iso], whichever way round.
String _span(Object? iso) {
  final at = DateTime.tryParse('${iso ?? ''}');
  if (at == null) return '—';
  final d = DateTime.now().difference(at).abs();
  if (d.inMinutes < 1) return 'under a minute';
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  if (d.inHours < 48) return '${d.inHours} h';
  return '${d.inDays} days';
}

bool _overdue(Map x) => x['respondBy'] != null && DateTime.parse(x['respondBy']).isBefore(DateTime.now()) && x['stage'] == 'AWAITING_RESPONSE';

class DisputesPage extends HookConsumerWidget {
  DisputesPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = useState('OPEN');
    // The two unfinished queues are loaded for the counts; the one being shown reuses the same request.
    List<Map>? queue(String s) {
      final v = ref.watch(viewProvider(vk('disputes', {'status': s}))).value;
      return v == null ? null : List<Map>.from(v);
    }

    final open = queue('OPEN'), review = queue('UNDER_REVIEW');
    final unfinished = open == null || review == null ? null : [...open, ...review];
    final overdue = unfinished?.where(_overdue).length, high = unfinished?.where((x) => x['priority'] == 'HIGH').length;
    String n(int? v) => v == null ? '—' : '$v';
    return PageScaffold(
      title: tr.disputes,
      subtitle: 'A buyer and a seller disagree about a deal, and Cleer is holding the money. Open one to read both sides and decide.',
      child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        KitRow(perRow: 4, children: [
          KitStat(label: 'Open', value: n(open?.length), hint: 'Waiting for replies or evidence', icon: Icons.gavel_outlined,
              tone: (open?.length ?? 0) > 0 ? PillTone.warn : PillTone.neutral, selected: status.value == 'OPEN', onTap: () => status.value = 'OPEN'),
          KitStat(label: 'Being reviewed', value: n(review?.length), hint: 'Staff are deciding', icon: Icons.fact_check_outlined,
              tone: PillTone.info, selected: status.value == 'UNDER_REVIEW', onTap: () => status.value = 'UNDER_REVIEW'),
          KitStat(label: 'Reply overdue', value: n(overdue), hint: (overdue ?? 0) > 0 ? 'The other side missed the deadline' : 'No missed deadlines', icon: Icons.timer_off_outlined,
              tone: (overdue ?? 0) > 0 ? PillTone.bad : PillTone.good),
          KitStat(label: 'High priority', value: n(high), hint: (high ?? 0) > 0 ? 'Handle these first' : 'None right now', icon: Icons.priority_high,
              tone: (high ?? 0) > 0 ? PillTone.bad : PillTone.good),
        ]),
        _gap,
        Align(
          alignment: Alignment.centerLeft,
          child: KitSwitch<String>(
            options: const {'OPEN': 'Open', 'UNDER_REVIEW': 'Being reviewed', 'RESOLVED': 'Resolved'},
            counts: {'OPEN': open?.length ?? 0, 'UNDER_REVIEW': review?.length ?? 0},
            value: status.value,
            onChanged: (v) => status.value = v,
          ),
        ),
        _gap,
        KitTile(
          title: switch (status.value) { 'OPEN' => 'Open disputes', 'UNDER_REVIEW' => 'Disputes being reviewed', _ => 'Resolved disputes' },
          help: switch (status.value) {
            'OPEN' => 'New disputes. The other side has 48 hours to reply; after that staff decide on the evidence there is. High priority comes first.',
            'UNDER_REVIEW' => 'Both sides have had their say. These need a decision from staff.',
            _ => 'Disputes that have been decided, kept for the record.',
          },
          child: AdminView(view: 'disputes', params: {'status': status.value}, builder: (context, d, _) {
            final rows = List<Map>.from(d)..sort((a, b) => (b['priority'] == 'HIGH' ? 1 : 0).compareTo(a['priority'] == 'HIGH' ? 1 : 0));
            if (rows.isEmpty) {
              return KitEmpty(switch (status.value) { 'OPEN' => 'No open disputes.', 'UNDER_REVIEW' => 'No disputes are waiting for a decision.', _ => 'No resolved disputes yet.' },
                  good: status.value != 'RESOLVED', icon: status.value != 'RESOLVED' ? Icons.check_circle_outline : Icons.inbox_outlined);
            }
            return KitTable(
              columns: const ['What it is about', 'Status', 'Opened', 'Reply due', 'Handled by'],
              flex: const [5, 5, 3, 3, 3],
              rows: [
                for (final x in rows)
                  KitTableRow([
                    KitTable.cell(_reasonName(x['reason']), strong: true),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      Pill(_stageName(x['stage']), tone: _stageTone(x['stage'])),
                      if (x['priority'] == 'HIGH') const Pill('High priority', tone: PillTone.bad),
                      if (_overdue(x)) const Pill('Reply overdue', tone: PillTone.bad),
                      if (x['isLateClaim'] == true) Pill(tr.lateClaim, tone: PillTone.warn),
                    ]),
                    KitTable.cell('${_span(x['createdAt'])} ago · ${when(x['createdAt'])}', muted: true),
                    KitTable.cell(x['respondBy'] == null || x['stage'] == 'DECIDED' ? '—' : when(x['respondBy']), muted: true),
                    KitTable.cell('${x['assigneeName'] ?? 'No one yet'}', muted: x['assigneeName'] == null),
                  ], onTap: () => context.go('/disputes/${x['id']}')),
              ],
            );
          }),
        ),
      ]),
    );
  }
}

class DisputeDetailPage extends ConsumerWidget {
  const DisputeDetailPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: tr.dispute,
      subtitle: 'Read both sides and the evidence, then decide who gets the money Cleer is holding.',
      actions: [TextButton.icon(onPressed: () => context.go('/disputes'), icon: const Icon(Icons.arrow_back, size: 18), label: Text(tr.backToAllDisputes))],
      child: AdminView(view: 'dispute', params: {'id': id}, builder: (context, d, refresh) {
        final dp = Map<String, dynamic>.from(d['dispute']);
        final a = Map<String, dynamic>.from(d['agreement'] ?? {});
        final canRequest = s?.can('support.reply') == true;
        final canDecide = s?.can('dispute.decide') == true;
        final open = dp['status'] != 'RESOLVED' && dp['status'] != 'DISMISSED';
        final phone = MediaQuery.sizeOf(context).width < 760;
        String side(String? uid) => uid == a['senderId'] ? tr.buyer : uid == a['recipientId'] ? tr.seller : tr.cleer;
        final raisedBy = side(dp['raisedById']);
        final otherSide = raisedBy == tr.buyer ? 'seller' : raisedBy == tr.seller ? 'buyer' : 'other side';
        final overdue = open && _overdue(dp);
        final evidence = List<Map>.from(d['evidence']);
        final identity = d['itemIdentity'] is Map ? Map<String, dynamic>.from(d['itemIdentity']) : null;
        final messages = List<Map>.from(d['messages']);

        final header = Container(
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: kitLine)),
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            KitIcon(Icons.gavel_outlined, tone: open ? (overdue ? PillTone.bad : PillTone.warn) : PillTone.good),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${_reasonName(dp['reason'])} · ${naira(a['amount'])}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: kitInk)),
              const SizedBox(height: 2),
              Text(tr.raisedByTheOn('${raisedBy.toLowerCase()}', '${when(dp['createdAt'])}', '${open ? ' · open for ${_span(dp['createdAt'])}' : ''}'), style: const TextStyle(fontSize: 13, color: kitMuted)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 4, children: [
                Pill(_stageName(dp['stage']), tone: _stageTone(dp['stage'])),
                if (dp['status'] == 'DISMISSED') const Pill('Dismissed', tone: PillTone.neutral),
                if (dp['priority'] == 'HIGH') const Pill('High priority', tone: PillTone.bad),
                if (overdue) const Pill('Reply overdue', tone: PillTone.bad),
                if (dp['isLateClaim'] == true) Pill(tr.lateClaim, tone: PillTone.warn),
              ]),
            ])),
          ]),
        );

        // What is needed next, in one sentence.
        final next = !open
            ? KitBanner(dp['decision'] != null ? 'This dispute is decided: ${_decisions[dp['decision']] ?? codeWords(dp['decision'])}. Nothing more to do.' : 'This dispute is closed. Nothing more to do.', tone: PillTone.good)
            : overdue
                ? KitBanner('The $otherSide did not reply by ${when(dp['respondBy'])}. ${canDecide ? 'You can now decide on the evidence there is.' : 'Staff can now decide on the evidence there is.'}', tone: PillTone.bad)
                : switch ('${dp['stage']}') {
                    'AWAITING_RESPONSE' => KitBanner('Waiting for the $otherSide to reply. They have until ${when(dp['respondBy'])} (${_span(dp['respondBy'])} left).', tone: PillTone.warn, icon: Icons.hourglass_empty),
                    'AWAITING_INFO' => const KitBanner('Staff asked for more evidence. Waiting for the buyer and seller to send it.', tone: PillTone.warn, icon: Icons.hourglass_empty),
                    _ => KitBanner(dp['assigneeName'] == null ? 'Ready for a decision, and no one is handling it yet. Assign it to yourself, then read the evidence.' : 'Ready for a decision. Read both sides and the evidence, then choose an outcome below.', icon: Icons.gavel_outlined),
                  };

        final complaint = KitTile(
          title: 'The complaint',
          help: 'Who complained, what about, and the deadlines.',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            KitFacts(labelWidth: phone ? 110 : 150, [
              ('Raised by', KitFacts.text(raisedBy)),
              ('Reason', KitFacts.text(_reasonName(dp['reason']))),
              ('In their words', SelectableText('${dp['description']}', style: const TextStyle(fontSize: 13.5, color: kitInk, height: 1.4))),
              ('Money held', KitFacts.text(naira(a['amount']))),
              // The IMEI or VIN the seller recorded before payment, and what the buyer said at handover. No lookup was made.
              if (identity != null) ...itemIdentityFacts(identity),
              ('Opened', KitFacts.text(when(dp['createdAt']))),
              ('Reply due by', Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                KitFacts.text(when(dp['respondBy'])),
                if (overdue) const Pill('Overdue', tone: PillTone.bad),
              ])),
              ('Handled by', KitFacts.text('${dp['assigneeName'] ?? 'No one yet'}')),
              if (dp['priority'] != null) ('Priority', KitFacts.text(codeWords(dp['priority']))),
              if (dp['isLateClaim'] == true) ('Late claim', KitFacts.text('Yes. It was raised after delivery was confirmed or the money was due to be released.')),
              if (dp['decision'] != null) ...[
                ('Decision', Align(alignment: Alignment.centerLeft, child: Pill('${_decisions[dp['decision']] ?? codeWords(dp['decision'])}${dp['decision'] == 'SPLIT' && dp['splitPercentToSeller'] != null ? ' · ${dp['splitPercentToSeller']}% to the seller' : ''}', tone: PillTone.good))),
                if ('${dp['decisionNote'] ?? ''}'.isNotEmpty) ('Note to both sides', KitFacts.text('${dp['decisionNote']}')),
                if (dp['decidedAt'] != null) ('Decided', KitFacts.text(when(dp['decidedAt']))),
              ],
            ]),
            _gap,
            OutlinedButton.icon(onPressed: () => context.go('/transactions/${dp['agreementId']}'), icon: const Icon(Icons.open_in_new, size: 16), label: Text(tr.openTheDeal)),
          ]),
        );

        final conversation = KitTile(
          title: 'What each side said',
          help: 'Messages about this dispute. The buyer and seller are on the left, Cleer is on the right.',
          child: messages.isEmpty
              ? const KitEmpty('No messages yet.', good: false, icon: Icons.chat_bubble_outline)
              : Column(children: [
                  for (final m in messages)
                    Align(
                      alignment: m['senderRole'] == 'BUYER' || m['senderRole'] == 'SELLER' ? Alignment.centerLeft : Alignment.centerRight,
                      child: Container(
                        margin: EdgeInsets.only(bottom: 8, left: m['senderRole'] == 'BUYER' || m['senderRole'] == 'SELLER' ? 0 : 36, right: m['senderRole'] == 'BUYER' || m['senderRole'] == 'SELLER' ? 36 : 0),
                        padding: const EdgeInsets.all(10),
                        constraints: const BoxConstraints(maxWidth: 440),
                        decoration: BoxDecoration(
                          color: m['senderRole'] == 'BUYER' ? AppColors.infoLight : m['senderRole'] == 'SELLER' ? AppColors.successLight : AppColors.surfaceSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${_sideName(m['senderRole'])} · ${when(m['createdAt'])}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: kitMuted)),
                          const SizedBox(height: 3),
                          SelectableText('${m['body']}', style: const TextStyle(fontSize: 13.5, color: kitInk, height: 1.35)),
                        ]),
                      ),
                    ),
                ]),
        );

        final evidenceTile = KitTile(
          title: 'Evidence',
          help: 'Photos, videos and notes each side sent in. Tap a file to open it.',
          note: evidence.isEmpty ? null : '${evidence.length} item${evidence.length == 1 ? '' : 's'}',
          child: KitTable(
            columns: const ['From', 'What', 'Note', 'Sent', 'File'],
            flex: const [2, 2, 5, 2, 3],
            empty: 'No one has sent any evidence yet.',
            rows: [
              for (final e in evidence)
                KitTableRow([
                  Pill(_sideName(e['side']), tone: _sideTone(e['side'])),
                  KitTable.cell(_kinds['${e['kind']}'] ?? codeWords(e['kind']), strong: true),
                  KitTable.cell('${e['note'] ?? '—'}', lines: 4, muted: e['note'] == null),
                  KitTable.cell(when(e['createdAt']), muted: true),
                  e['key'] != null ? FileChip(k: e['key']) : KitTable.cell('No file', muted: true),
                ]),
            ],
          ),
        );

        final actions = KitTile(
          title: 'What you can do',
          help: open ? 'A decision moves the money and cannot be undone. You will be asked for a reason, which is saved to the audit log.' : null,
          child: !open
              ? const KitBanner('This dispute is closed, so there is nothing left to do here.', tone: PillTone.good)
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  KitAction(
                    title: 'Take this dispute',
                    text: 'Puts your name on it so the team knows you are handling it.',
                    button: tr.assignToMe,
                    onPressed: () async { if (await runAdminAction(context, ref, 'dispute.assign', {'disputeId': id})) refresh(); },
                  ),
                  if (canRequest)
                    KitAction(
                      title: 'Ask for more evidence',
                      text: 'Sends one message to both the buyer and the seller saying what to send.',
                      button: 'Ask both sides',
                      onPressed: () => _requestInfo(context, ref, refresh),
                    ),
                  if (canDecide && dp['returnState'] == 'REVIEW')
                    KitAction(
                      title: 'Rebook the failed return',
                      text: 'Use this after the courier has refunded its previous booking. A second admin must approve before another booking can be made.',
                      button: 'Record courier refund',
                      onPressed: () async {
                        var reference = '';
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (dialog) => AlertDialog(
                            title: Text(tr.disputesConfirmTheCourierRefund),
                            content: TextField(
                              decoration: const InputDecoration(labelText: 'Courier refund reference'),
                              onChanged: (value) => reference = value.trim(),
                            ),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(dialog), child: Text(tr.cancel)),
                              FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(tr.disputesRequestApproval)),
                            ],
                          ),
                        );
                        if (confirmed != true || reference.isEmpty || !context.mounted) return;
                        if (await runAdminAction(context, ref, 'delivery.retryReturn',
                          {'disputeId': id, 'courierRefundReference': reference}, sensitive: true,
                          confirmText: 'The previous courier cost has been refunded. Request approval to book again?')) refresh();
                      },
                    ),
                  if (canDecide) ...[
                    const KitSub('Decide'),
                    if (dp['reason'] != 'booking_no_show')
                      KitAction(
                        title: 'The seller is right',
                        text: 'Pays the held money out to the seller.',
                        button: tr.releaseToSeller,
                        onPressed: () async { if (await _decide(context, ref, 'RELEASE_TO_SELLER')) refresh(); },
                      ),
                    KitAction(
                      title: 'The buyer is right',
                      text: 'Sends the held money back to the buyer.',
                      button: tr.refundBuyer,
                      danger: true,
                      onPressed: () async { if (await _decide(context, ref, 'REFUND_BUYER')) refresh(); },
                    ),
                    KitAction(
                      title: dp['reason'] == 'booking_no_show' ? 'Award the booking deposit' : 'Both are partly right',
                      text: dp['reason'] == 'booking_no_show' ? 'The seller keeps 30% of the booking price and the buyer gets 70% back.' : 'Shares the held money between them. You choose how much the seller gets.',
                      button: dp['reason'] == 'booking_no_show' ? tr.awardBookingDeposit : tr.split,
                      onPressed: () async { if (await _decide(context, ref, 'SPLIT', bookingNoShow: dp['reason'] == 'booking_no_show')) refresh(); },
                    ),
                  ] else
                    const KitBanner('You can prepare this dispute, but only staff with the “Decide disputes” permission can rule on it.'),
                ]),
        );

        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          header,
          _gap,
          next,
          _gap,
          KitRow(children: [complaint, conversation]),
          _gap,
          evidenceTile,
          _gap,
          _DeliveryRecord(events: List.from(d['deliveryEvents'] ?? []), chain: d['chain']),
          _gap,
          KitRow(children: [
            DisputeCopilot(
              disputeId: id,
              onDraftRequest: open && canRequest
                  ? (draft) => _requestInfo(context, ref, refresh, draft: draft)
                  : null,
            ),
            actions,
          ]),
        ]);
      }),
    );
  }

  Future<void> _requestInfo(
    BuildContext context,
    WidgetRef ref,
    VoidCallback refresh, {
    String? draft,
  }) async {
    final body = await showDialog<String>(
      context: context,
      builder: (_) => _EvidenceRequestDialog(draft: draft),
    );
    if (body == null || !context.mounted) return;
    final sent = await runAdminAction(context, ref, 'dispute.requestInfo', {
      'disputeId': id,
      'body': body,
      'to': 'BOTH',
    });
    if (sent && context.mounted) refresh();
  }

  Future<bool> _decide(BuildContext context, WidgetRef ref, String decision, {bool bookingNoShow = false}) async {
    int split = bookingNoShow ? 30 : 50;
    bool prohibited = false;
    final note = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
          title: Text(switch (decision) { 'RELEASE_TO_SELLER' => tr.releaseToSeller, 'REFUND_BUYER' => tr.refundBuyer, _ => tr.splitFunds }),
          content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (decision == 'SPLIT' && bookingNoShow) Text(tr.bookingDepositDecision),
            if (decision == 'SPLIT' && !bookingNoShow) Row(children: [Text(tr.toSeller), Expanded(child: Slider(value: split.toDouble(), min: 10, max: 90, divisions: 8, label: '$split%', onChanged: (v) => set(() => split = v.round()))), Text('$split%')]),
            if (decision == 'REFUND_BUYER') CheckboxListTile(contentPadding: EdgeInsets.zero, value: prohibited, onChanged: (v) => set(() => prohibited = v ?? false), title: Text(tr.prohibitedItemListedByTheSeller), subtitle: Text(tr.buyerGetsThe2FeeBack)),
            TextField(controller: note, maxLines: 3, decoration: InputDecoration(labelText: tr.messageToBothParties, border: OutlineInputBorder())),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr.cancel)), FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr.continue2e026))],
        )));
    if (ok != true || !context.mounted) return false;
    return runAdminAction(context, ref, 'dispute.decide', {'disputeId': id, 'decision': decision, if (decision == 'SPLIT') 'splitPercentToSeller': split, if (decision == 'REFUND_BUYER') 'prohibited': prohibited, 'publicNote': note.text.trim().isEmpty ? null : note.text.trim()}, sensitive: true, confirmText: tr.recordDecisionCannotBeUndone);
  }
}

class _EvidenceRequestDialog extends HookWidget {
  const _EvidenceRequestDialog({this.draft});

  final String? draft;

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController(text: draft);
    useListenable(controller);
    final body = controller.text.trim();
    return AlertDialog(
      scrollable: true,
      title: Text(tr.requestInformation),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr.sentToBothPartiesAndAdded),
            if (draft != null) ...[
              const SizedBox(height: 8),
              Text(tr.reviewEvidenceRequest),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              maxLength: 1000,
              maxLines: 5,
              decoration: InputDecoration(
                hintText: tr.eGPleaseUploadAnUnboxing,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr.cancel),
        ),
        FilledButton(
          onPressed: body.isEmpty || body.length > 1000
              ? null
              : () => Navigator.pop(context, body),
          child: Text(tr.send),
        ),
      ],
    );
  }
}

/// Every delivery step with its photos and place. Each step is sealed against the one before, so a changed record shows up.
class _DeliveryRecord extends StatelessWidget {
  const _DeliveryRecord({required this.events, required this.chain});
  final List events;
  final Map? chain;
  @override
  Widget build(BuildContext context) => KitTile(
        title: 'Delivery record',
        help: 'Each step of the delivery, with who reported it, where, and any photos. Cleer seals every step so it cannot be changed afterwards.',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (chain != null && events.isNotEmpty)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Pill(chain!['ok'] == true ? 'Seal checked: nothing was changed' : 'Seal broken: the record was changed', tone: chain!['ok'] == true ? PillTone.good : PillTone.bad)),
          if (chain != null && chain!['ok'] != true && events.isNotEmpty)
            const Padding(padding: EdgeInsets.only(bottom: 12), child: KitBanner('This delivery record does not match its seal. Do not rely on it alone; tell a supervisor.', tone: PillTone.bad)),
          KitTable(
            columns: const ['Step', 'Reported by', 'When', 'Details', 'Seal'],
            flex: const [3, 3, 2, 6, 2],
            empty: 'There are no delivery steps for this deal.',
            rows: [
              for (final e in events)
                KitTableRow([
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(e['type'] == 'ISSUE' ? Icons.error_outline : e['lat'] != null ? Icons.place_outlined : Icons.circle_outlined, size: 16, color: e['type'] == 'ISSUE' ? AppColors.error : kitMuted),
                    const SizedBox(width: 6),
                    Flexible(child: KitTable.cell(e['type'] == 'ISSUE' ? 'Problem reported' : codeWords(e['type']), strong: true)),
                  ]),
                  KitTable.cell(_sources['${e['source']}'] ?? codeWords(e['source'])),
                  KitTable.cell(when(e['occurredAt']), muted: true),
                  Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (e['note'] != null) Text('${e['note']}', style: const TextStyle(fontSize: 13.5, color: kitInk)),
                    if (e['lat'] != null) Text(tr.location('${(e['lat'] as num).toStringAsFixed(5)}', '${(e['lng'] as num).toStringAsFixed(5)}'), style: const TextStyle(fontSize: 12.5, color: kitMuted)),
                    for (final k in (e['mediaKeys'] as List? ?? [])) FileChip(k: k as String),
                    if (e['note'] == null && e['lat'] == null && (e['mediaKeys'] as List? ?? []).isEmpty) KitTable.cell('—', muted: true),
                  ]),
                  Text((e['hash'] as String? ?? '').padRight(8).substring(0, 8), style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: kitMuted)),
                ]),
            ],
          ),
        ]),
      );
}
