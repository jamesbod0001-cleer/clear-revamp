import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _statuses = [
  '',
  'DRAFT',
  'AWAITING_RECIPIENT',
  'AWAITING_FUNDING',
  'FUNDED',
  'IN_PROGRESS',
  'READY_FOR_RELEASE',
  'DISPUTED',
  'PROCESSING_RELEASE',
  'RELEASED',
  'CANCELLED',
  'REJECTED',
];

// ---- plain words for the codes on a deal (kept here; labels.dart has the shared ones) --------------------------
const _dealStatus = {'DRAFT': 'Draft, not sent yet', 'AWAITING_FUNDING': 'Waiting for payment', 'CANCELLED': 'Cancelled', 'REJECTED': 'Declined'};
String _statusName(Object? s) => _dealStatus['$s'] ?? statusWords(s);

/// One sentence on where the deal and its money are.
const _statusMeaning = {
  'DRAFT': 'The deal is still being written. Nobody has paid.',
  'AWAITING_RECIPIENT': 'The deal was sent. The other person has not accepted it yet.',
  'AWAITING_FUNDING': 'Both people agreed. The buyer has not paid yet.',
  'FUNDED': 'The buyer has paid. Cleer is holding the money until the deal is done.',
  'IN_PROGRESS': 'The seller is delivering. Cleer is holding the buyer’s money.',
  'READY_FOR_RELEASE': 'The deal is done. The money is waiting to go to the seller.',
  'PROCESSING_RELEASE': 'Cleer is sending the money to the seller’s bank.',
  'RELEASED': 'The seller has been paid. This deal is finished.',
  'DISPUTED': 'One side raised a dispute. The money stays with Cleer until it is decided.',
  'CANCELLED': 'The deal was cancelled.',
  'REJECTED': 'The other person declined the deal.',
};

PillTone _statusTone(Object? s) => switch ('$s') {
      'AWAITING_RECIPIENT' || 'AWAITING_FUNDING' || 'PROCESSING_RELEASE' => PillTone.warn,
      'REJECTED' || 'CANCELLED' || 'DRAFT' => PillTone.neutral,
      _ => toneFor('$s'),
    };

const _delivery = {'COURIER': 'Courier delivery', 'RIDER': 'Rider delivery', 'BUS': 'Sent by bus park', 'MEETUP': 'Meet in person', 'DIGITAL': 'Digital, nothing to ship'};
String _deliveryName(Object? m) => _delivery['$m'] ?? codeWords(m);

/// Categories are mostly already words ("Goods"); only tidy the ones stored as codes.
String _categoryName(Object? c) => c == null ? '—' : RegExp(r'[a-z]').hasMatch('$c') ? '$c' : codeWords(c);

String _lower(Object? code) => codeWords(code).toLowerCase();

const _releaseBlock = {
  'RISK_REVIEW': 'a risk review is open',
  'DISPUTE': 'a dispute is open',
  'LATE_CLAIM': 'the buyer reported a problem late',
  'DISPUTE_HOLD_REVIEW': 'a dispute ended and someone must check the money before it moves',
  'ADMIN_FREEZE': 'staff froze it',
  'CANCEL_REVIEW': 'a cancellation is waiting for review',
  'DELIVERY_ISSUE': 'there is a problem with the delivery',
  'TRUSTED_PERSON_REPORT': 'a trusted person reported a problem',
  'WHATSAPP_PROBLEM': 'the buyer or seller reported a problem on WhatsApp',
};
String _releaseBlockWords(Object? r) => r == null ? 'no reason was recorded' : '$r'.startsWith('DISPUTE:') ? _releaseBlock['DISPUTE']! : _releaseBlock['$r'] ?? _lower(r);

const _payoutHold = {
  'DUPLICATE_COLLECTION': 'the buyer may have paid twice',
  'LEDGER_MISMATCH': 'the amounts in our records do not match',
  'NAME_MISMATCH': 'the bank account name does not match the seller',
};
/// `SAFETY_HOLD:<rule>` is a payout a safety rule stopped before anything went to the bank (process-payouts): it is
/// shown as that, with the rule, so nobody chases the bank for it.
String _payoutHoldWords(Object? r) => r == null
    ? 'no reason was recorded'
    : '$r'.startsWith('SAFETY_HOLD:')
        ? 'a safety check stopped it before anything was sent, not the bank (${_lower('$r'.substring('SAFETY_HOLD:'.length))})'
        : _payoutHold['$r'] ?? _lower(r);

const _disputeOutcome = {'RELEASE_TO_SELLER': 'the seller was paid', 'REFUND_BUYER': 'the buyer was refunded', 'REFUND_TO_BUYER': 'the buyer was refunded', 'SPLIT': 'the money was split'};

/// The note stored with a status, e.g. `CANCEL:SELLER_DECLINED` or `SPLIT:30`.
String _outcomeWords(Object? r) {
  final s = '$r', i = s.indexOf(':');
  final head = i < 0 ? s : s.substring(0, i), tail = i < 0 ? '' : s.substring(i + 1);
  return switch (head) {
    'CANCEL' => 'Cancelled: ${_lower(tail)}',
    'DISPUTE' => 'Dispute decided: ${_disputeOutcome[tail] ?? _lower(tail)}',
    'SPLIT' => 'The money was split ($tail%)',
    'LIMIT_EXCEEDED' => 'Over the account’s limit',
    _ => codeWords(s),
  };
}

const _tier = {'PHONE': 'Phone number only', 'NIN': 'ID verified', 'BUSINESS': 'Business verified'};
const _historyKind = {'CORE_STATUS': 'Deal', 'DELIVERY_STATUS': 'Delivery', 'LEGACY_SNAPSHOT': 'Older record'};

const _gap = SizedBox(height: 12);
const _pageSize = 200;

/// Every deal, newest first: search and filter on top, then one table. Opening a row shows the whole deal.
class TransactionsPage extends HookWidget {
  const TransactionsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final status = useState('');
    final q = useState('');
    final shown = useState(_pageSize);
    final ctl = useTextEditingController();
    final phone = MediaQuery.sizeOf(context).width < 600;
    void clearFilters() {
      ctl.clear();
      q.value = '';
      status.value = '';
      shown.value = _pageSize;
    }

    final filtered = status.value.isNotEmpty || q.value.isNotEmpty;
    return PageScaffold(
      title: tr.transactions,
      subtitle: 'Every deal on Cleer, newest first. Search or filter, then open a deal to see the money, the two people and what you can do.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: phone ? double.infinity : 320,
            child: TextField(
              controller: ctl,
              textInputAction: TextInputAction.search,
              onSubmitted: (v) {
                shown.value = _pageSize;
                q.value = v.trim();
              },
              decoration: const InputDecoration(isDense: true, filled: true, fillColor: Colors.white, prefixIcon: Icon(Icons.search), labelText: 'Search by deal code or description', hintText: 'Type, then press Enter', border: OutlineInputBorder()),
            ),
          ),
          SizedBox(
            width: phone ? double.infinity : 260,
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: status.value,
              key: ValueKey(status.value),
              decoration: const InputDecoration(isDense: true, filled: true, fillColor: Colors.white, labelText: 'Status', border: OutlineInputBorder()),
              items: [for (final s in _statuses) DropdownMenuItem(value: s, child: Text(s.isEmpty ? tr.allStatuses : _statusName(s), overflow: TextOverflow.ellipsis))],
              onChanged: (v) {
                shown.value = _pageSize;
                status.value = v ?? '';
              },
            ),
          ),
          if (filtered) TextButton.icon(onPressed: clearFilters, icon: const Icon(Icons.filter_alt_off_outlined, size: 18), label: Text(tr.showAllTransactions)),
        ]),
        _gap,
        Expanded(
          child: AdminView(
            view: 'transactions',
            params: {
              if (status.value.isNotEmpty) 'status': status.value,
              if (q.value.isNotEmpty) 'q': q.value,
            },
            builder: (context, d, _) {
              final rows = List<Map>.from(d);
              final page = rows.take(shown.value).toList();
              return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                KitTile(
                  title: 'Deals',
                  help: 'Tap a deal to open it.',
                  note: rows.isEmpty ? null : page.length < rows.length ? 'Showing ${page.length} of ${rows.length}' : tr.transactionsShowingCount(rows.length),
                  child: rows.isEmpty
                      ? KitEmpty(filtered ? 'No deals match your search or filter. Clear the filters to see them all.' : 'There are no deals yet.', icon: Icons.search_off, good: false)
                      : Column(children: [
                          KitTable(
                            columns: const ['Deal', 'Type', 'Amount', 'Status', 'Created'],
                            flex: const [6, 4, 2, 4, 3],
                            rows: [
                              for (final a in page)
                                KitTableRow([
                                  Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                                    KitTable.cell('${a['code'] ?? '—'}', strong: true, lines: 1),
                                    if ('${a['description'] ?? ''}'.isNotEmpty) KitTable.cell('${a['description']}', muted: true),
                                  ]),
                                  KitTable.cell('${_categoryName(a['category'])}${a['deliveryMethod'] != null ? ' · ${_deliveryName(a['deliveryMethod'])}' : ''}'),
                                  KitTable.cell(naira(a['amount']), strong: true, lines: 1),
                                  Wrap(spacing: 6, runSpacing: 4, children: [
                                    Pill(_statusName(a['status']), tone: _statusTone(a['status'])),
                                    if (a['autoReleaseBlocked'] == true) Pill(tr.releaseBlocked, tone: PillTone.warn),
                                  ]),
                                  KitTable.cell(when(a['createdAt']), muted: true, lines: 1),
                                ], onTap: () => context.go('/transactions/${a['id']}')),
                            ],
                          ),
                          if (page.length < rows.length)
                            Padding(padding: const EdgeInsets.only(top: 12), child: OutlinedButton(onPressed: () => shown.value += _pageSize, child: Text(tr.showMore('${(rows.length - page.length).clamp(0, _pageSize)}')))),
                        ]),
                ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

/// One deal, in the order staff read it: what it is and who is in it, what is blocked, the facts,
/// what you can do, then everything that has happened.
class TransactionDetailPage extends HookConsumerWidget {
  const TransactionDetailPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reveal = useState(false);
    final revealReason = useState<String?>(null);
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: tr.transaction,
      subtitle: 'Everything about one deal: the money, the two people, what you can do and what has happened so far.',
      actions: [
        if (s?.can('pii.reveal') == true)
          TextButton.icon(
            onPressed: () async {
              if (reveal.value) {
                reveal.value = false;
                revealReason.value = null;
                return;
              }
              final reason = await requestDataRevealReason(context);
              if (reason != null && context.mounted) {
                revealReason.value = reason;
                reveal.value = true;
              }
            },
            icon: Icon(reveal.value ? Icons.visibility_off : Icons.visibility, size: 18),
            label: Text(reveal.value ? 'Hide full names and phone numbers' : 'Show full names and phone numbers (logged)'),
          ),
        TextButton.icon(onPressed: () => context.go('/transactions'), icon: const Icon(Icons.arrow_back, size: 18), label: Text(tr.allDeals)),
      ],
      child: AdminView(
        view: 'transaction',
        params: {
          'id': id,
          'reveal': reveal.value,
          if (revealReason.value != null) 'reason': revealReason.value,
        },
        builder: (context, d, refresh) {
          final a = Map<String, dynamic>.from(d['agreement']);
          final buyer = d['buyer'] as Map?, seller = d['seller'] as Map?;
          final status = '${a['status']}';
          final history = List<Map>.from(d['history'] ?? [])..sort((x, y) => '${x['createdAt']}'.compareTo('${y['createdAt']}'));
          final chat = List<Map>.from(d['chat'] ?? []);

          String who(Object? userId) => userId == a['senderId'] ? tr.buyer : userId == a['recipientId'] ? tr.seller : 'Cleer';
          String changedBy(Object? v) => v == null
              ? '—'
              : v == a['senderId'] ? tr.buyer : v == a['recipientId'] ? tr.seller : RegExp(r'^[A-Z_:]+$').hasMatch('$v') ? 'Cleer (automatic)' : 'Someone else';

          // ---- header: what the deal is, how much, where it stands, who is in it -------------------------------
          final header = KitTile(
            icon: Icons.handshake_outlined, tone: _statusTone(status),
            title: '${a['shortCode'] ?? 'Deal'} · ${a['description'] ?? 'No description'}',
            help: _statusMeaning[status],
            trailing: Pill(_statusName(status), tone: _statusTone(status)),
            child: KitRow(perRow: 3, children: [
              KitStat(icon: Icons.payments_outlined, label: 'Amount', value: naira(a['amount'] as num?)),
              KitStat(icon: Icons.person_outline, label: 'Buyer (pays)', value: '${buyer?['name'] ?? '—'}', hint: buyer == null ? 'Nobody yet' : '${buyer['phone'] ?? 'No phone'}'),
              KitStat(icon: Icons.storefront_outlined, label: 'Seller (gets paid)', value: '${seller?['name'] ?? '—'}', hint: seller == null ? 'Nobody yet' : '${seller['phone'] ?? 'No phone'}'),
            ]),
          );

          // ---- what is blocked --------------------------------------------------------------------------------
          final issues = <(PillTone, String)>[
            if (a['payoutHold'] == true) (PillTone.bad, 'The seller’s payout is on hold because ${_payoutHoldWords(a['payoutHoldReason'])}. The seller is not paid until this is fixed.'),
            if (a['autoReleaseBlocked'] == true) (PillTone.warn, 'The money will not go to the seller by itself because ${_releaseBlockWords(a['autoReleaseBlockReason'])}.'),
            if (status == 'DISPUTED') (PillTone.bad, 'This deal is in dispute. The money stays with Cleer until the dispute is decided.'),
            for (final (label, u) in [(tr.buyer, buyer), (tr.seller, seller)])
              if (u != null && !['ACTIVE', 'null'].contains('${u['status']}')) (PillTone.bad, 'The ${label.toLowerCase()}’s account is ${_lower(u['status'])}.'),
          ];
          final attention = KitTile(
            icon: Icons.error_outline, tone: PillTone.bad,
            title: 'Needs attention (${issues.length})',
            help: 'These are stopping the deal or its money from moving.',
            child: Column(children: [
              for (final (i, (tone, text)) in issues.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: KitBanner(text, tone: tone)),
            ]),
          );

          // ---- facts ------------------------------------------------------------------------------------------
          final facts = KitTile(
            icon: Icons.description_outlined,
            title: 'Deal details',
            help: 'What was agreed and the key dates.',
            child: KitFacts(labelWidth: 130, [
              ('Deal code', SelectableText('${a['shortCode'] ?? '—'}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: kitInk))),
              ('What it is for', KitFacts.text('${a['description'] ?? '—'}')),
              ('Type', KitFacts.text(_categoryName(a['category']))),
              if (a['deliveryMethod'] != null) ('Delivery', KitFacts.text(_deliveryName(a['deliveryMethod']))),
              ('Amount', KitFacts.text(naira(a['amount'] as num?))),
              ('Status', Align(alignment: Alignment.centerLeft, child: Pill(_statusName(status), tone: _statusTone(status)))),
              if (a['statusReason'] != null) ('Outcome', KitFacts.text(_outcomeWords(a['statusReason']))),
              ('Created', KitFacts.text(when(a['createdAt'] as String?))),
              if (a['fundedAt'] != null) ('Buyer paid', KitFacts.text(when(a['fundedAt'] as String?))),
              if (a['releaseEligibleAt'] != null) ('Seller can be paid from', KitFacts.text(when(a['releaseEligibleAt'] as String?))),
            ]),
          );

          Widget person(String label, String help, IconData icon, Map? u) => KitTile(
                icon: icon,
                title: label,
                help: help,
                child: u == null
                    ? const KitEmpty('Nobody has joined on this side yet.', icon: Icons.person_off_outlined, good: false)
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        KitFacts(labelWidth: 110, [
                          ('Name', KitFacts.text('${u['name'] ?? '—'}')),
                          ('Phone', KitFacts.text('${u['phone'] ?? '—'}')),
                          ('Verified by', KitFacts.text(_tier['${u['tier']}'] ?? codeWords(u['tier']))),
                          ('Trust score', KitFacts.text(u['trust'] == null ? 'None yet' : '${u['trust']}')),
                          ('Account', Align(alignment: Alignment.centerLeft, child: Pill(codeWords(u['status']), tone: toneFor('${u['status']}')))),
                          ('Total traded', KitFacts.text(naira(u['lifetimeVolume'] as num?))),
                        ]),
                        const SizedBox(height: 8),
                        OutlinedButton(onPressed: () => context.go('/risk/user/${u['id']}'), child: Text(tr.openThis('${label.toLowerCase()}'))),
                      ]),
              );

          // ---- what you can do --------------------------------------------------------------------------------
          final actions = <Widget>[
            if (a['activeShipmentId'] != null)
              KitAction(
                title: 'See the delivery',
                text: 'Where the item is now, and the photos and codes that prove each step.',
                button: tr.openDelivery,
                onPressed: () => context.go('/deliveries/${a['activeShipmentId']}'),
              ),
            if (a['autoReleaseBlocked'] == true && s?.can('dispute.decide') == true)
              KitAction(
                title: 'Let the money go to the seller again',
                text: 'Removes the block, so the seller is paid by itself when the deal is done. You will be asked for a reason.',
                button: tr.unblockRelease,
                onPressed: () async {
                  if (await runAdminAction(context, ref, 'release.unblock', {'agreementId': id}, sensitive: true, confirmText: tr.unblockAutoRelease)) refresh();
                },
              ),
            // Courier lost the parcel: the buyer was refunded; the courier's insurance pays the seller the item's value.
            // One person records it, a second approves (the server holds it for approval), once per deal.
            if (a['cancelReason'] == 'PARCEL_LOST' && s?.can('refund.issue') == true)
              KitAction(
                title: 'Pay the seller the courier’s insurance',
                text: 'Enter what the courier paid Cleer for the lost parcel and their settlement reference. Up to the item’s value. A second admin must approve before it is sent.',
                button: 'Record insurance payout',
                onPressed: () async {
                  final claim = await _insuranceDialog(context, itemValue: ((a['amount'] as num?) ?? 0) - ((a['deliveryFee'] as num?) ?? 0));
                  if (claim == null || !context.mounted) return;
                  if (await runAdminAction(context, ref, 'delivery.insurancePayout', {'agreementId': id, 'amount': claim.amount, 'courierReference': claim.reference}, sensitive: true,
                      confirmText: 'Send ₦${claim.amount} to the seller for courier settlement ${claim.reference}? A second admin must approve first.')) refresh();
                },
              ),
            // A payout waiting only because the seller's bank account is new: payout staff can ask to end the wait.
            if (s?.can('payout.retry') == true && d['newBankWait'] is Map)
              KitAction(
                title: 'End the new-bank wait',
                text: 'The seller’s ${d['newBankWait']['bank']} account ••${d['newBankWait']['last4']} is new, so this payout waits until ${when(d['newBankWait']['until'])} as a safety check. '
                    'End the wait only after checking with the seller that they added this account. A second admin must approve.',
                button: 'End wait',
                onPressed: () async {
                  if (await runAdminAction(context, ref, 'payout.releaseNewBankHold', {'agreementId': id}, sensitive: true,
                      confirmText: 'End the new-bank wait and pay this seller now? A second admin must approve first.')) refresh();
                },
              ),
            // The server says when a held payout is waiting: the deal itself, or one milestone of a deal still in progress.
            if (s?.can('payout.retry') == true && a['payoutHold'] == true && d['payoutHeld'] is Map) ...[
              if (a['payoutHoldReason'] == 'NAME_MISMATCH' && d['payoutNameCheck'] is Map)
                _NameCheck(check: Map<String, dynamic>.from(d['payoutNameCheck']), canReveal: s?.can('pii.reveal') == true, onAccept: (bankName) async {
                  if (await runAdminAction(context, ref, 'payout.acceptName', {'agreementId': id, 'bankName': bankName}, sensitive: true,
                      confirmText: 'Accept “$bankName” as this seller’s own name? A second admin must approve before the payout goes out.')) refresh();
                }),
              KitAction(
                primary: a['payoutHoldReason'] != 'NAME_MISMATCH',
                title: 'Try the payout again',
                text: 'Sends the seller’s money to the same bank account again. Cleer tries up to 3 more times.',
                button: tr.retryPayout,
                onPressed: () async {
                  if (await runAdminAction(context, ref, 'payout.retry', {'agreementId': id}, sensitive: true, confirmText: tr.retryThePayout3MoreAttempts)) refresh();
                },
              ),
              KitAction(
                title: 'Pay a different bank account',
                text: 'Sends the payout to another of the seller’s own saved accounts. Use it when the first account keeps failing.',
                button: 'Change account',
                onPressed: () async {
                  final others = otherPayoutAccounts(d['payoutHeld']);
                  final picked = await showDialog<Map>(
                    context: context,
                    builder: (dd) => AlertDialog(
                      title: Text(tr.changePayoutAccount),
                      content: SizedBox(
                        width: 380,
                        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(others.isEmpty
                              ? 'The seller has no other saved bank account. Ask them to add one in the app under Profile, Payout account, then come back here.'
                              : 'Choose one of the seller’s own saved accounts. Only the bank and the last 4 digits are shown.'),
                          for (final o in others)
                            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.account_balance_outlined), title: Text('${o['bank'] ?? 'Bank'} ••${o['last4']}'), onTap: () => Navigator.pop(dd, o)),
                        ]),
                      ),
                      actions: [TextButton(onPressed: () => Navigator.pop(dd), child: Text(tr.cancel))],
                    ),
                  );
                  if (picked != null &&
                      context.mounted &&
                      await runAdminAction(context, ref, 'payout.changeDestination', {
                        'agreementId': id,
                        'bankCode': picked['bankCode'],
                        'last4': picked['last4'],
                      }, sensitive: true, confirmText: 'Send this payout to ${picked['bank'] ?? 'the bank account'} ••${picked['last4']} instead?')) {
                    refresh();
                  }
                },
              ),
            ],
            if (s?.can('refund.issue') == true)
              for (final refund in (d['retryableRefunds'] as List? ?? const []).whereType<Map>())
                KitAction(
                  title: 'Retry failed partial refund',
                  text: 'Cleer checks the original refund with Flutterwave before sending this amount again. A second admin must approve.',
                  button: refund['retryRequested'] != true ? 'Request refund retry' : 'Retry requested',
                  onPressed: () async {
                    if (refund['retryRequested'] == true) return;
                    if (await runAdminAction(context, ref, 'refund.retryReleased', {'refundId': refund['id']}, sensitive: true,
                        confirmText: 'Retry the failed refund of ${naira(refund['amount'] as num?)}? A second admin must approve.')) refresh();
                  },
                ),
            if (s?.can('refund.issue') == true &&
                ['AWAITING_RECIPIENT', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED', 'CANCELLED', 'REJECTED'].contains(a['status']))
              KitAction(
                danger: true,
                title: 'Refund the buyer',
                text: 'Sends the buyer’s money back. You pick the reason, which decides who pays the Cleer fee. This cannot be undone.',
                button: tr.refundBuyer,
                onPressed: () async {
                  if (await _refundDialog(context, ref, id, a)) refresh();
                },
              ),
          ];
          final canDo = KitTile(
            icon: Icons.touch_app_outlined,
            title: 'What you can do',
            help: 'Only the actions that fit this deal’s status and your role are shown. Money actions ask for a reason and are logged.',
            child: actions.isEmpty
                ? const KitEmpty('There is nothing to do on this deal right now.', icon: Icons.info_outline, good: false)
                : Column(children: actions),
          );

          // ---- what happened ----------------------------------------------------------------------------------
          final timeline = KitTile(
            icon: Icons.history,
            title: 'What has happened',
            help: 'Every change to this deal, oldest first.',
            child: KitTable(
              columns: const ['When', 'What', 'Changed from', 'Changed to', 'By'],
              flex: const [3, 2, 4, 4, 3],
              empty: 'Nothing has changed on this deal yet.',
              rows: [
                for (final h in history)
                  KitTableRow([
                    KitTable.cell(when(h['createdAt'] as String?), muted: true, lines: 1),
                    KitTable.cell(_historyKind['${h['context']}'] ?? codeWords(h['context'])),
                    KitTable.cell(h['oldStatus'] == null ? 'New' : _statusName(h['oldStatus']), muted: true),
                    KitTable.cell(_statusName(h['newStatus']), strong: true),
                    KitTable.cell(changedBy(h['changedBy'])),
                  ]),
              ],
            ),
          );
          final messages = KitTile(
            icon: Icons.chat_bubble_outline,
            title: 'Messages between buyer and seller',
            help: 'What they wrote to each other in this deal’s chat. Use it as evidence when they disagree.',
            child: KitTable(
              columns: const ['When', 'From', 'Message', ''],
              flex: const [3, 2, 9, 3],
              empty: 'They have not sent each other any messages.',
              rows: [
                for (final m in chat)
                  KitTableRow([
                    KitTable.cell(when(m['createdAt'] as String?), muted: true, lines: 1),
                    KitTable.cell(who(m['senderId']), strong: true, lines: 1),
                    KitTable.cell('${m['body'] ?? 'Sent a photo'}', lines: 6),
                    m['flagged'] == true ? Pill(m['flagReason'] == null ? tr.flagged : 'Flagged: ${_lower(m['flagReason'])}', tone: PillTone.bad) : const SizedBox.shrink(),
                  ]),
              ],
            ),
          );

          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            header,
            if (issues.isNotEmpty) ...[_gap, attention],
            _gap,
            KitRow(flex: const [4, 3, 3], breakAt: 1000, children: [
              facts,
              person(tr.buyer, 'The person paying.', Icons.person_outline, buyer),
              person(tr.seller, 'The person being paid.', Icons.storefront_outlined, seller),
            ]),
            _gap,
            canDo,
            _gap,
            timeline,
            _gap,
            messages,
          ]);
        },
      ),
    );
  }
}

/// v7: the reason decides who carries the 2% payment fee (FEE_POLICY in amplify/functions/shared/rules.ts).
Future<bool> _refundDialog(
  BuildContext context,
  WidgetRef ref,
  String id,
  Map a,
) async {
  String reason = 'ADMIN';
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(tr.refundBuyer),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (v, l, h) in [
                (
                  'SELLER_NO_DELIVERY',
                  tr.sellerDidnTDeliver,
                  tr.feeRefundedToBuyerTakenFrom,
                ),
                (
                  'PROHIBITED',
                  tr.prohibitedItem,
                  tr.feeRefundedToBuyerTakenFrom,
                ),
                (
                  'PARCEL_LOST',
                  tr.parcelLostByCourier,
                  tr.parcelLostRefundHint,
                ),
                (
                  'ADMIN',
                  tr.otherChooseFeeHandling,
                  tr.useForGoodwillOrCleerErrors,
                ),
              ])
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: v,
                  groupValue: reason,
                  onChanged: (x) => set(() => reason = x!),
                  title: Text(l),
                  subtitle: Text(h),
                ),
              // The money is the same for every reason: the payment fee and any courier money already spent are
              // not refunded, and the seller owes nothing afterwards.
              Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(tr.theBuyerGetsBackWhatThey),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: Text(tr.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(tr.continue2e026),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  return runAdminAction(
    context,
    ref,
    'refund.issue',
    {
      'agreementId': id,
      'reason': reason,
    },
    sensitive: true,
    confirmText: tr.refund('${naira(a['amount'] as num?)}'),
  );
}

/// The seller's saved accounts a held payout could move to: every one except the account it is set to now.
List<Map> otherPayoutAccounts(Object? payoutHeld) => [
      if (payoutHeld is Map)
        for (final o in (payoutHeld['accounts'] as List? ?? const [])) if (o is Map && o['current'] != true) o,
    ];

/// A payout held because the bank's name for the account did not match the seller's verified name. Shows the two
/// names side by side so staff can judge whether it is the same person, and accept the bank's spelling if so.
class _NameCheck extends StatelessWidget {
  const _NameCheck({required this.check, required this.onAccept, required this.canReveal});
  final Map<String, dynamic> check;
  final bool canReveal;
  final void Function(String bankName) onAccept;
  @override
  Widget build(BuildContext context) {
    final bankName = check['bankName'] as String?, verified = check['verifiedName'] as String?;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.amberTint.withValues(alpha: 0.45), border: Border.all(color: kitLine), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.isThisTheSamePerson, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kitInk)),
        Text(tr.theBanksNameForThePayout,
            style: TextStyle(fontSize: 12.5, color: kitMuted, height: 1.35)),
        const SizedBox(height: 8),
        KitFacts([
          ('Name at the bank', KitFacts.text(bankName ?? 'Not on file yet. Press “Retry payout” once and come back in 5 minutes.')),
          ('Verified name on Cleer', KitFacts.text(verified ?? (canReveal
              ? 'Hidden. Choose “Show full names and phone numbers” at the top to see it.'
              : 'Hidden. Your role cannot see full names. Ask for “See hidden personal details” for a short time under “My access & security”, then come back and show the names.'))),
          ('Payout account', KitFacts.text('${check['bank'] ?? 'Bank'} ••${check['accountLast4'] ?? ''}')),
        ], labelWidth: 170),
        const SizedBox(height: 8),
        KitAction(
          primary: true,
          title: 'Same person: accept this bank name',
          text: bankName == null || verified == null
              ? 'You need to see both names before you can accept.'
              : 'Payouts to this one account are allowed under this bank name. A second admin must approve. The seller’s verified name does not change.',
          button: 'Accept bank name',
          onPressed: bankName == null || verified == null ? null : () => onAccept(bankName),
        ),
        Text(tr.differentPersonDoNotAcceptAsk,
            style: TextStyle(fontSize: 12.5, color: kitMuted, height: 1.35)),
      ]),
    );
  }
}


/// What the courier paid for a lost parcel, and their settlement reference. Capped at the item's value.
Future<({num amount, String reference})?> _insuranceDialog(BuildContext context, {required num itemValue}) {
  final amount = TextEditingController(), reference = TextEditingController();
  return showDialog<({num amount, String reference})>(
    context: context,
    builder: (dialog) => StatefulBuilder(builder: (dialog, setState) {
      final n = num.tryParse(amount.text.replaceAll(',', '').trim());
      final ok = n != null && n > 0 && n <= itemValue && reference.text.trim().length >= 3;
      return AlertDialog(
        title: Text(tr.transactionsCourierInsurancePayout),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            key: const Key('insurance-amount'),
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Amount the courier paid (₦)', helperText: 'Up to the item’s value: ₦$itemValue'),
            onChanged: (_) => setState(() {}),
          ),
          TextField(
            key: const Key('insurance-reference'),
            controller: reference,
            decoration: const InputDecoration(labelText: 'Courier’s settlement reference'),
            onChanged: (_) => setState(() {}),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(), child: Text(tr.transactionsCancel)),
          FilledButton(onPressed: ok ? () => Navigator.of(dialog).pop((amount: n, reference: reference.text.trim())) : null, child: Text(tr.transactionsContinue)),
        ],
      );
    }),
  );
}
