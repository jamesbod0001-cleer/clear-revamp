import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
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
  'UNAUTHORISED_CANCEL': [tr.theCancelWasRevertedAutomatically, tr.checkTheUserSAppVersion, tr.repeatedAttemptsReviewTheAccount],
  'FEE_RECOVERY': [tr.sellerHasNoPayoutsComingContact],
  'OTHER': [tr.readTheSummaryAndRouteTo],
};

class ExceptionsPage extends HookConsumerWidget {
  ExceptionsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = useState('OPEN');
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: tr.exceptions,
      actions: [SegmentedButton<String>(segments: [ButtonSegment(value: 'OPEN', label: Text(tr.open)), ButtonSegment(value: 'IN_PROGRESS', label: Text(tr.inProgress)), ButtonSegment(value: 'RESOLVED', label: Text(tr.resolved))], selected: {status.value}, onSelectionChanged: (v) => status.value = v.first)],
      child: AdminView(view: 'exceptions', params: {'status': status.value}, builder: (context, d, refresh) {
        final rows = List<Map>.from(d)..sort((a, b) => _sev(b['severity']).compareTo(_sev(a['severity'])));
        if (rows.isEmpty) return Center(child: Text(tr.noCases));
        return ListView(children: [
          for (final e in rows)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: Section(
              title: '${e['kind']} · ${e['summary']}',
              trailing: Pill('${e['severity']}', tone: toneFor(e['severity'])),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (e['suggestedAction'] != null) Text(tr.suggested('${e['suggestedAction']}'), style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                for (final (i, step) in (playbook[e['kind']] ?? playbook['OTHER']!).indexed) Text('${i + 1}. $step'),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (e['agreementId'] != null) OutlinedButton(onPressed: () => context.go('/transactions/${e['agreementId']}'), child: Text(tr.transaction)),
                  if (e['userId'] != null) OutlinedButton(onPressed: () => context.go('/risk/user/${e['userId']}'), child: Text(tr.user)),
                  if (s?.can('risk.manage') == true && e['status'] == 'OPEN') OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'exception.update', {'id': e['id'], 'status': 'IN_PROGRESS'})) refresh(); }, child: Text(tr.takeIt)),
                  if (s?.can('risk.manage') == true && e['status'] != 'RESOLVED') FilledButton(onPressed: () async {
                    final c = TextEditingController();
                    final ok = await showDialog<bool>(context: context, builder: (dd) => AlertDialog(title: Text(tr.resolution516aa), content: SizedBox(width: 400, child: TextField(controller: c, autofocus: true, maxLines: 3)), actions: [TextButton(onPressed: () => Navigator.pop(dd, false), child: Text(tr.cancel)), FilledButton(onPressed: () => Navigator.pop(dd, true), child: Text(tr.resolve))]));
                    if (ok == true && c.text.trim().isNotEmpty && context.mounted && await runAdminAction(context, ref, 'exception.update', {'id': e['id'], 'status': 'RESOLVED', 'resolution': c.text.trim()})) refresh();
                  }, child: Text(tr.resolve)),
                ]),
                if (e['resolution'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr.resolution('${e['resolution']}'))),
              ]),
            )),
        ]);
      }),
    );
  }
}

int _sev(String? s) => switch (s) { 'HIGH' => 3, 'MEDIUM' => 2, _ => 1 };
