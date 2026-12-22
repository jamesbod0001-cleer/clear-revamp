import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/data/staff_rules.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Every edge case lands here with a suggested action. Severity HIGH first.
final playbook = {
  'ACCOUNT_TAKEOVER': [tr.freezeAccountSignOutEverywhere, tr.callTheRegisteredPhoneConfirmRecent, tr.reversePayoutAccountChangesMadeIn, tr.unfreezeOnlyAfterNinSelfieRe],
  'PAYOUT_FAILED': [tr.checkBankStatusAccountName, tr.ifNameMismatchAskUserFor, tr.retryPayoutFromTheTransaction],
  'CHARGEBACK': [tr.pullProofChainChatAsEvidence, tr.respondToTheCardNetworkBefore, tr.freezeBuyerIfPatternRepeats],
  'DUPLICATE_ACCOUNT': [tr.compareDeviceBankPhone, tr.freezeTheNewerAccountIfSame, tr.keepFundsInEscrowUntilResolved],
  'NAME_MISMATCH': [tr.compareNimcNameVsAccountBank, tr.approveInIdCacIfIt, tr.rejectIfADifferentPerson],
  'COURIER_LOST': [tr.openClaimWithCourier, tr.keepFundsInEscrow, tr.refundBuyerIfCourierConfirmsLoss],
  'LATE_CLAIM': [tr.compareSellerPackingPhotosVideoWith, tr.checkHandoverCodeGps, tr.decideInTheDispute],
  'SILENT_BUYER': [tr.reviewProofChain, tr.callBuyerTwiceOver24h, tr.releaseIfProofIsConsistentUnblock],
  'LIMIT_BREACH': [tr.checkForSplitTransactionsAcrossAccounts, tr.askUserToVerifyNinCac],
  'SUSPICIOUS_LINK': [tr.reviewChat, tr.warnSenderRestrictIfRepeated, tr.reportLookAlikeDomainsForTakedown],
  'INSIDER_RISK': [tr.reviewStaffAuditLog, tr.revokeTemporaryAccess, tr.escalateToSuperAdmin],
  'CANCEL_REVIEW': [tr.openCancellations, tr.lookForPayThenCancelWithin, tr.approveToRefundFeeKeptOr],
  'RETURN_REVIEW': [
    'The seller agreed to refund after the item was sent. The money stays held in the dispute.',
    'Agree the item’s return with both sides (or record that the buyer keeps it), and check what the courier cost.',
    'Then decide the dispute: refund the buyer once the item is back, with any courier cost taken from the held money.',
  ],
  'UNAUTHORISED_CANCEL': [tr.theCancelWasRevertedAutomatically, tr.checkTheUserSAppVersion, tr.repeatedAttemptsReviewTheAccount],
  'FEE_RECOVERY': [tr.sellerHasNoPayoutsComingContact],
  'DATA_EXPORT': [
    'Press “Prepare the export”. A second admin must approve it.',
    'Once approved, open “My access & security”, find it under “Your requests” and press “Carry out”.',
    'Copy the link you are shown and email it to the customer’s confirmed address straight away, within 72 hours of their request. The link can stop working within hours, so ask them to download the file the same day.',
    'If the link was lost or has stopped working, press “Prepare the export” again to get a new one.',
    'When the customer has the file, press “Mark as resolved” on this case.',
  ],
  'OTHER': [tr.readTheSummaryAndRouteTo],
};

// Plain words for the kinds of case; labels.dart has no entries for these.
const _kinds = <String, String>{
  'ACCOUNT_TAKEOVER': 'Someone else may be using this account',
  'IDENTITY_LIVENESS_FAILED': 'Selfie did not look like a live person',
  'PAYOUT_FAILED': 'A payout to a seller failed',
  'CHARGEBACK': 'A buyer’s bank reversed a card payment',
  'DUPLICATE_ACCOUNT': 'One person may have two accounts',
  'NAME_MISMATCH': 'Name on the ID does not match the account',
  'COURIER_LOST': 'A courier lost a parcel',
  'DELIVERY_BOOKING': 'A courier booking needs checking',
  'COURIER_WALLET_LOW': 'A courier account has run out of money',
  'LATE_CLAIM': 'A problem was reported after delivery',
  'SILENT_BUYER': 'Buyer has not confirmed delivery',
  'LIMIT_BREACH': 'Account went over its limit',
  'SUSPICIOUS_LINK': 'A suspicious link was sent in chat',
  'INSIDER_RISK': 'Unusual activity by a staff member',
  'CANCEL_REVIEW': 'A cancellation needs a decision',
  'RETURN_REVIEW': 'A refund after delivery needs the item back first',
  'UNAUTHORISED_CANCEL': 'A cancel was tried without permission',
  'FEE_RECOVERY': 'A fee is still owed by a seller',
  'DATA_EXPORT': 'A customer asked for their data',
  'OTHER': 'Something needs a person to look',
};
String _kind(Object? code) => _kinds['$code'] ?? codeWords(code);
const _priority = {'HIGH': 'High priority', 'MEDIUM': 'Medium priority', 'LOW': 'Low priority'};
const _tabs = {'OPEN': 'Open', 'IN_PROGRESS': 'In progress', 'RESOLVED': 'Resolved'};
const _emptyWords = {'OPEN': 'No open cases. Nothing new needs attention.', 'IN_PROGRESS': 'No cases are being worked on right now.', 'RESOLVED': 'No cases have been resolved yet.'};
const _gap = SizedBox(height: 12);

class ExceptionsPage extends HookConsumerWidget {
  ExceptionsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = useState('OPEN');
    final s = ref.watch(sessionProvider).value;
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    return PageScaffold(
      title: 'Problems to fix',
      subtitle: 'Unusual cases the system could not sort out by itself. Each one lists the steps to follow. High priority comes first.',
      actions: [KitSwitch<String>(options: _tabs, value: status.value, onChanged: (v) => status.value = v)],
      child: AdminView(view: 'exceptions', params: {'status': status.value}, builder: (context, d, refresh) {
        final rows = List<Map>.from(d)..sort((a, b) => _sev(b['severity']).compareTo(_sev(a['severity'])));
        int count(int sev) => rows.where((e) => _sev(e['severity']) == sev).length;
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          KitRow(perRow: 4, children: [
            KitStat(label: '${_tabs[status.value]} cases', value: '${rows.length}', hint: 'In this list', icon: Icons.inbox_outlined),
            KitStat(label: 'High priority', value: '${count(3)}', hint: status.value == 'RESOLVED' ? 'Already closed' : 'Deal with these first', icon: Icons.error_outline, tone: count(3) > 0 ? PillTone.bad : PillTone.neutral),
            KitStat(label: 'Medium priority', value: '${count(2)}', hint: status.value == 'RESOLVED' ? 'Already closed' : 'Deal with these next', icon: Icons.warning_amber_rounded, tone: count(2) > 0 ? PillTone.warn : PillTone.neutral),
            KitStat(label: 'Low priority', value: '${count(1)}', hint: status.value == 'RESOLVED' ? 'Already closed' : 'When you have time', icon: Icons.low_priority),
          ]),
          _gap,
          if (rows.isEmpty) KitTile(title: '${_tabs[status.value]} cases', child: KitEmpty(_emptyWords[status.value]!, icon: status.value == 'OPEN' ? Icons.check_circle_outline : Icons.info_outline, good: status.value == 'OPEN')),
          for (final e in rows)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Builder(builder: (context) {
              final steps = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (e['suggestedAction'] != null) ...[KitBanner('Suggested next step: ${e['suggestedAction']}', icon: Icons.lightbulb_outline), _gap],
                const KitSub('Steps to follow', first: true),
                for (final (i, step) in (playbook[e['kind']] ?? playbook['OTHER']!).indexed)
                  Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(width: 20, height: 20, margin: const EdgeInsets.only(right: 10), alignment: Alignment.center, decoration: const BoxDecoration(color: kitCanvas, shape: BoxShape.circle),
                        child: Text('${i + 1}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: kitInk))),
                    Expanded(child: Text(step, style: const TextStyle(fontSize: 13.5, color: kitInk, height: 1.35))),
                  ])),
                if (e['createdAt'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr.raised('${when(e['createdAt'])}'), style: const TextStyle(fontSize: 12.5, color: kitMuted))),
                if (e['resolution'] != null) Padding(padding: const EdgeInsets.only(top: 10), child: KitBanner('How it was resolved: ${e['resolution']}', tone: PillTone.good)),
              ]);
              final actions = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (e['agreementId'] != null) KitAction(title: 'The deal', text: 'See the payment, delivery and chat this case is about.', button: 'Open deal', onPressed: () => context.go('/transactions/${e['agreementId']}')),
                if (e['userId'] != null && s?.can('customers.read') == true) KitAction(title: 'The customer', text: 'Their profile and history, and fixes for sign-in problems.', button: 'Open customer', onPressed: () => context.go('/customers/${Uri.encodeComponent('${e['userId']}')}')),
                if (e['userId'] != null && (s?.can('risk.manage') == true || s?.can('account.actions') == true)) KitAction(title: 'Account controls', text: 'Freeze the account, sign them out everywhere or suspend their store.', button: 'Open controls', onPressed: () => context.go('/risk/user/${e['userId']}')),
                if (e['kind'] == 'DATA_EXPORT' && e['userId'] != null && e['status'] != 'RESOLVED' && s?.can('data.export') == true)
                  KitAction(title: 'Prepare the export', text: 'Builds a file of everything Cleer holds about this customer. A second admin must approve, then you carry it out and get a link to send. Do it again if the link was lost or has stopped working.', button: 'Prepare', primary: true,
                      onPressed: () => runAdminAction(context, ref, 'dataExport.fulfil', {'userId': e['userId']}, sensitive: true, confirmText: 'Prepare this customer’s data export? A second admin must approve.')),
                // Bank check from abroad: the surname at the bank is different. Open the proof, then accept or refuse.
                if (e['bankCheck'] is Map && (e['bankCheck'] as Map)['status'] == 'REVIEW' && s?.can('kyc.review') == true) ...[
                  Text('The bank says ${(e['bankCheck'] as Map)['senderAccountName'] ?? 'another name'} (${(e['bankCheck'] as Map)['bankName'] ?? 'bank'} ••${(e['bankCheck'] as Map)['last4'] ?? ''}).',
                      style: const TextStyle(fontSize: 13.5, color: kitInk)),
                  if ((e['bankCheck'] as Map)['proofKey'] is String) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: FileChip(key: const Key('bank-name-proof'), k: (e['bankCheck'] as Map)['proofKey'] as String, label: 'Proof of name change')),
                  KitAction(title: 'Accept the new surname', text: 'The certificate or deed poll links the two names. The account becomes their payout bank, with the usual new-bank hold.', button: 'Accept', primary: true,
                      onPressed: () async { if (await runAdminAction(context, ref, 'bankCheck.decideName', {'id': (e['bankCheck'] as Map)['id'], 'approve': true}, sensitive: true)) refresh(); }),
                  KitAction(title: 'Refuse it', text: 'The proof doesn’t link the names. They are told, and can try another account in their verified name.', button: 'Refuse',
                      onPressed: () async { if (await runAdminAction(context, ref, 'bankCheck.decideName', {'id': (e['bankCheck'] as Map)['id'], 'approve': false}, sensitive: true)) refresh(); }),
                ],
                if (s?.can('risk.manage') == true && e['status'] == 'OPEN') KitAction(title: 'Take this case', text: 'Moves it to “In progress” so others know someone is on it.', button: tr.takeIt,
                    onPressed: () async { if (await runAdminAction(context, ref, 'exception.update', {'id': e['id'], 'status': 'IN_PROGRESS'})) refresh(); }),
                if (canResolveCase(e, s?.permissions ?? const {})) KitAction(title: 'Mark as resolved', text: 'Write what you did. The case then moves to “Resolved”.', button: tr.resolve, primary: true, onPressed: () async {
                  final c = TextEditingController();
                  final ok = await showDialog<bool>(context: context, builder: (dd) => AlertDialog(title: Text(tr.howWasThisResolved), content: SizedBox(width: 400, child: TextField(controller: c, autofocus: true, maxLines: 3, decoration: const InputDecoration(hintText: 'Say what you did, in a sentence or two.', border: OutlineInputBorder()))), actions: [TextButton(onPressed: () => Navigator.pop(dd, false), child: Text(tr.cancel)), FilledButton(onPressed: () => Navigator.pop(dd, true), child: Text(tr.resolve))]));
                  if (ok == true && c.text.trim().isNotEmpty && context.mounted && await runAdminAction(context, ref, resolveCaseAction(s?.permissions ?? const {}), {'id': e['id'], 'status': 'RESOLVED', 'resolution': c.text.trim()})) refresh();
                }),
              ]);
              final tone = toneFor(e['severity']);
              return KitTile(
                icon: tone == PillTone.bad ? Icons.error_outline : tone == PillTone.warn ? Icons.warning_amber_rounded : Icons.flag_outlined, tone: tone,
                title: _kind(e['kind']),
                help: '${e['summary']}',
                trailing: Pill(_priority['${e['severity']}'] ?? 'Low priority', tone: tone),
                child: wide
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 6, child: steps), const SizedBox(width: 20), Expanded(flex: 5, child: actions)])
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [steps, _gap, actions]),
              );
            })),
        ]);
      }),
    );
  }
}

int _sev(String? s) => switch (s) { 'HIGH' => 3, 'MEDIUM' => 2, _ => 1 };
