import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/bulk_select.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

const _gap = SizedBox(height: 12);

// Plain words for codes that have no entry in labels.dart.
/// Why an ID check did not pass by itself (same wording the customer page uses).
const _idReasons = <String, String>{
  'NIN_NOT_FOUND': 'The ID number was not found.',
  'BVN_NOT_FOUND': 'The BVN was not found.',
  'NIN_IN_USE': 'This NIN is already verified on another Cleer account.',
  'BVN_IN_USE': 'This BVN is already verified on another Cleer account.',
  'IDENTITY_IN_USE': 'This person is already verified on another Cleer account.',
  'NAME_MISMATCH': 'The name on the ID does not match the profile name.',
  'FACE_MISMATCH': 'The selfie did not match the ID photo.',
  'FACE_MATCH_REVIEW': 'The selfie match was borderline, so a person needs to look.',
  'LIVENESS_FAILED': 'The selfie did not look like a live person (a photo of a photo or screen, or poor light).',
  'FACE_NOT_DETECTED': 'No face was found in the selfie.',
  'MULTIPLE_FACES': 'More than one face was in the selfie.',
  'UNDERAGE': 'The ID shows the person is under 18.',
  'DOB_UNVERIFIED': 'The date of birth on the ID could not be read.',
  'IDENTITY_LINK_REQUIRED': 'Old rule: the BVN reply carried no NIN.',
  'FACE_CHECK_UNAVAILABLE': 'The ID was found, but the automatic selfie comparison failed. Compare the selfie with the ID photo.',
  'POSSIBLE_DUPLICATE': 'The same name and date of birth is already verified on another account. Check whether it is the same person.',
  'ATTEMPT_LIMIT': 'They used up their tries, so a person needs to look.',
  'PROVIDER_ERROR': 'The ID service was not available.',
  'REJECTED_BY_REVIEW': 'A reviewer rejected the check.',
  'RESET_BY_OPS': 'Staff cleared this verification.',
};
String _idReason(Object? code) => code == null || '$code'.isEmpty ? 'Not recorded' : _idReasons['$code'] ?? codeWords(code);
const _idStatuses = {'VERIFIED': 'Verified', 'FAILED': 'Did not pass', 'MANUAL_REVIEW': 'Waiting for a reviewer', 'PENDING': 'In progress'};
String _idStatus(Object? code) => _idStatuses['$code'] ?? statusWords(code);
const _businessTypes = {'BN': 'Business name (BN)', 'RC': 'Registered company (RC)'};
const _accountStatuses = {'ACTIVE': 'Active', 'FROZEN': 'Frozen', 'SUSPENDED': 'Suspended', 'PAUSED': 'Paused', 'LIVE': 'Live'};
String _accountStatus(Object? code) => _accountStatuses['$code'] ?? codeWords(code);
const _tiers = {'PHONE': 'Phone verified only', 'NIN': 'ID verified', 'BUSINESS': 'Business verified'};

/// A match score from 0 to 1 as a percentage with a word, so a number is never left unexplained.
(String, PillTone) _score(Object? v) {
  if (v is! num) return ('Not measured', PillTone.neutral);
  final pct = v <= 1 ? v * 100 : v.toDouble();
  return ('${pct.round()}% · ${pct >= 85 ? 'Strong' : pct >= 60 ? 'Borderline' : 'Weak'}', pct >= 85 ? PillTone.good : pct >= 60 ? PillTone.warn : PillTone.bad);
}

String _cap(Object? s) {
  final t = '${s ?? ''}'.trim();
  return t.isEmpty ? '—' : t[0].toUpperCase() + t.substring(1);
}

/// One record inside a tile: a heading with its status, then facts and actions (side by side on a wide screen).
class _Record extends StatelessWidget {
  const _Record({required this.title, required this.pill, required this.facts, required this.actions, this.first = false, this.check});
  final String title;
  final Widget pill;
  final Widget? check;
  final List<Widget> facts, actions;
  final bool first;
  @override
  Widget build(BuildContext context) {
    final left = Column(crossAxisAlignment: CrossAxisAlignment.start, children: facts);
    final right = Column(crossAxisAlignment: CrossAxisAlignment.start, children: actions);
    return Container(
      margin: EdgeInsets.only(top: first ? 0 : 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      decoration: BoxDecoration(border: Border.all(color: kitLine), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (check != null) check!,
          Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: kitInk)),
          pill,
        ]),
        const SizedBox(height: 6),
        if (MediaQuery.sizeOf(context).width >= 1000)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 6, child: left), const SizedBox(width: 20), Expanded(flex: 5, child: Padding(padding: const EdgeInsets.only(top: 6), child: right))])
        else ...[left, const SizedBox(height: 8), right],
      ]),
    );
  }
}

/// NIN manual reviews (borderline name/face matches) + CAC business submissions.
class VerificationPage extends HookConsumerWidget {
  const VerificationPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revealReason = useState<String?>(null);
    final chosenIds = useState(<String>{});
    final chosenLocked = useState(<String>{});
    final revealed = revealReason.value != null;
    final narrow = MediaQuery.sizeOf(context).width < 480;
    final labelWidth = narrow ? 104.0 : 160.0;
    Future<void> toggleReveal() async {
      if (revealReason.value != null) { revealReason.value = null; return; }
      final reason = await requestDataRevealReason(context);
      if (reason != null) revealReason.value = reason;
    }

    return PageScaffold(
        title: 'ID & business checks',
        subtitle: 'Customers whose ID or business registration could not be confirmed automatically. Look at each one, then approve or reject it.',
        actions: [OutlinedButton.icon(onPressed: toggleReveal, icon: Icon(revealed ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18), label: Text(revealed ? 'Hide details' : 'Show hidden details'))],
        child: AdminView(view: 'kycQueue', params: {'reveal': revealReason.value != null, if (revealReason.value != null) 'reason': revealReason.value}, builder: (context, d, refresh) {
          final ids = List<Map>.from(d['identity']);
          final biz = List<Map>.from(d['business']);
          final locked = List<Map>.from(d['locked'] ?? const []);
          // A case that left the queue (decided elsewhere) drops out of the selection.
          final pickedIds = stillListed(chosenIds.value, ids.map((v) => '${v['id']}'));
          final pickedLocked = stillListed(chosenLocked.value, locked.map((l) => '${l['userId']}'));
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            KitRow(perRow: 3, children: [
              KitStat(label: 'ID checks waiting', value: '${ids.length}', hint: 'Need a person to decide', icon: Icons.badge_outlined, tone: ids.isEmpty ? PillTone.neutral : PillTone.warn),
              KitStat(label: 'Business checks waiting', value: '${biz.length}', hint: 'CAC registrations to review', icon: Icons.storefront_outlined, tone: biz.isEmpty ? PillTone.neutral : PillTone.warn),
              KitStat(label: 'Locked out', value: '${locked.length}', hint: 'Cannot try again until unlocked', icon: Icons.lock_outline, tone: locked.isEmpty ? PillTone.neutral : PillTone.bad),
            ]),
            _gap,
            if (!revealed && ids.isNotEmpty) ...[
              const KitBanner('Legal names are hidden. To approve an ID, first choose “Show hidden details” and say why. Every time details are shown, it is logged.', icon: Icons.visibility_off_outlined),
              _gap,
            ],
            if (locked.isNotEmpty) ...[
              KitTile(
                icon: Icons.lock_outline, tone: PillTone.bad,
                title: 'Locked out of ID verification',
                help: 'These customers failed 5 times in 7 days, so they cannot try again. Open the customer to look at their attempts. Unlock only if the person is genuine.',
                child: Column(children: [
                  BulkBar(count: pickedLocked.length, total: locked.length,
                      onToggleAll: () => chosenLocked.value = toggleAll(pickedLocked, [for (final l in locked) '${l['userId']}']),
                      actions: [
                        FilledButton.tonal(onPressed: pickedLocked.isEmpty ? null : () async {
                          if (await runBulkIdentityAction(context, ref, 'identity.unlock', pickedLocked, confirmText: 'Unlock ID verification for ${pickedLocked.length} customers? A second admin must approve. Each one gets 3 new tries.')) { chosenLocked.value = {}; refresh(); }
                        }, child: Text(tr.verificationUnlockChosen(pickedLocked.length))),
                      ]),
                  KitTable(
                  columns: const ['', 'Customer', 'Locked since', 'Status', ''], flex: const [1, 4, 3, 2, 5],
                  rows: [
                    for (final l in locked)
                      KitTableRow([
                        Align(alignment: Alignment.centerLeft, child: BulkCheck(id: '${l['userId']}', selected: pickedLocked.contains('${l['userId']}'), full: pickedLocked.length >= bulkLimit,
                            onChanged: () => chosenLocked.value = toggleSelected(pickedLocked, '${l['userId']}'))),
                        KitTable.cell('${(l['user'] as Map?)?['name'] ?? 'Customer ${l['userId']}'}', strong: true),
                        KitTable.cell(when(l['lockedAt'])),
                        const Align(alignment: Alignment.centerLeft, child: Pill('Cannot retry', tone: PillTone.bad)),
                        Wrap(spacing: 8, runSpacing: 6, alignment: narrow ? WrapAlignment.start : WrapAlignment.end, children: [
                          OutlinedButton(onPressed: () => context.go('/customers/${Uri.encodeComponent('${l['userId']}')}'), child: Text(tr.openCustomer)),
                          FilledButton.tonal(onPressed: () async { if (await runAdminAction(context, ref, 'identity.unlock', {'userId': l['userId']}, sensitive: true, confirmText: 'Unlock ID verification? Earlier attempts stop counting and they get 3 new tries.')) refresh(); }, child: Text(tr.unlock)),
                        ]),
                      ]),
                  ],
                ),
                ]),
              ),
              _gap,
            ],
            KitTile(
              icon: Icons.badge_outlined, tone: ids.isEmpty ? PillTone.neutral : PillTone.warn,
              title: 'ID checks waiting for you',
              help: 'The automatic check was not sure about these people. Compare the name and selfie with the ID record, then approve or reject.',
              note: ids.isEmpty ? null : '${ids.length} waiting',
              child: ids.isEmpty ? const KitEmpty('No ID checks are waiting.') : Column(children: [
                BulkBar(count: pickedIds.length, total: ids.length,
                    onToggleAll: () => chosenIds.value = toggleAll(pickedIds, [for (final v in ids) '${v['id']}']),
                    actions: [
                      // Approving stays one at a time: each legal name and selfie must be compared by a person.
                      FilledButton.tonal(style: FilledButton.styleFrom(foregroundColor: AppColors.error), onPressed: pickedIds.isEmpty ? null : () async {
                        if (await runBulkIdentityAction(context, ref, 'kyc.reject', pickedIds, confirmText: 'Reject ${pickedIds.length} ID checks? Each customer is told to try again.')) { chosenIds.value = {}; refresh(); }
                      }, child: Text(tr.verificationRejectChosen(pickedIds.length))),
                    ]),
                for (final (i, v) in ids.indexed)
                  _Record(
                    first: i == 0,
                    check: BulkCheck(id: '${v['id']}', selected: pickedIds.contains('${v['id']}'), full: pickedIds.length >= bulkLimit,
                        onChanged: () => chosenIds.value = toggleSelected(pickedIds, '${v['id']}')),
                    title: '${v['idType'] ?? 'NIN'} ending ${v['ninLast4'] ?? '••••'}',
                    pill: Pill(_idStatus(v['status'] ?? 'MANUAL_REVIEW'), tone: PillTone.warn),
                    facts: [
                      KitFacts(labelWidth: labelWidth, [
                        ('Reason', KitFacts.text(_idReason(v['failureReason']))),
                        ('Legal name on ID', revealed
                            ? KitFacts.text('${v['legalFirstName'] ?? ''} ${v['legalLastName'] ?? ''}'.trim().isEmpty ? 'Not provided' : '${v['legalFirstName'] ?? ''} ${v['legalLastName'] ?? ''}'.trim())
                            : Text(tr.hiddenChooseShowHiddenDetailsTo, style: TextStyle(fontSize: 13.5, color: kitMuted))),
                        ('Name match', Align(alignment: Alignment.centerLeft, child: Pill(_score(v['nameMatchScore']).$1, tone: _score(v['nameMatchScore']).$2))),
                        ('Live person check', Align(alignment: Alignment.centerLeft, child: Pill(_score(v['livenessScore']).$1, tone: _score(v['livenessScore']).$2))),
                        ('Age', v['adultVerified'] == true
                            ? KitFacts.text('18 or over, confirmed from the ID')
                            : Text(tr.notConfirmedAs18OrOver, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.error))),
                        if (v['selfieKey'] != null) ('Selfie', Align(alignment: Alignment.centerLeft, child: FileChip(k: v['selfieKey'], label: 'Open selfie'))),
                        if (v['registerPhotoKey'] != null) ('ID photo', Align(alignment: Alignment.centerLeft, child: FileChip(k: v['registerPhotoKey'], label: 'Open ID photo'))),
                        if (v['possibleDuplicateOf'] != null) ('Other account', Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => context.go('/customers/${Uri.encodeComponent('${v['possibleDuplicateOf']}')}'), child: Text(tr.verificationOpenTheOtherAccount)))),
                        if (v['provider'] != null) ('Checked with', KitFacts.text('${v['provider']}')),
                        ('Sent in', KitFacts.text(when(v['createdAt']))),
                      ]),
                    ],
                    actions: [
                      KitAction(title: 'Approve this ID', primary: true, button: tr.approve,
                          text: v['adultVerified'] != true ? 'Not available: the person is not confirmed as 18 or over.' : revealed ? 'Marks this person as ID verified.' : 'Show hidden details first, so you can check the legal name.',
                          onPressed: v['adultVerified'] == true && revealReason.value != null ? () async { if (await runAdminAction(context, ref, 'kyc.approve', {'id': v['id']}, sensitive: true, confirmText: tr.approveNinFor('${v['legalFirstName'] ?? ''}', '${v['legalLastName'] ?? ''}'))) refresh(); } : null),
                      KitAction(title: 'Reject this ID', danger: true, button: tr.reject, text: 'Marks this ID check as failed.',
                          onPressed: () async { if (await runAdminAction(context, ref, 'kyc.reject', {'id': v['id']}, sensitive: true, confirmText: tr.rejectThisNinCheck)) refresh(); }),
                      KitAction(title: 'See the customer', button: 'Open customer', text: 'Their profile, earlier attempts and deals.',
                          onPressed: () => context.go('/customers/${Uri.encodeComponent('${v['userId']}')}')),
                    ],
                  ),
              ]),
            ),
            _gap,
            KitTile(
              icon: Icons.storefront_outlined, tone: biz.isEmpty ? PillTone.neutral : PillTone.warn,
              title: 'Business checks waiting for you',
              help: 'Businesses that sent their CAC registration. Check the documents against the CAC record, then approve or reject. Approving raises the limit to ₦20m.',
              note: biz.isEmpty ? null : '${biz.length} waiting',
              child: biz.isEmpty ? const KitEmpty('No business checks are waiting.') : Column(children: [
                for (final (i, b) in biz.indexed)
                  _Record(
                    first: i == 0,
                    title: '${b['registeredName'] ?? 'Business name not given'}',
                    pill: b['status'] == 'UNDER_REVIEW' ? const Pill('Name found on CAC record', tone: PillTone.good) : const Pill('Name not found on CAC record', tone: PillTone.warn),
                    facts: [
                      if (b['status'] != 'UNDER_REVIEW') const Padding(padding: EdgeInsets.only(bottom: 6), child: KitBanner('The person’s name was not found on the CAC record. Check the documents carefully.', tone: PillTone.warn)),
                      KitFacts(labelWidth: labelWidth, [
                        ('Registration', KitFacts.text('${_businessTypes['${b['type']}'] ?? codeWords(b['type'])} · ${b['number'] ?? '—'}')),
                        ('Their role', KitFacts.text(_cap(b['role']))),
                        ('CAC status', KitFacts.text(b['registryStatus'] == null ? '—' : codeWords(b['registryStatus']))),
                        ('Documents', List<String>.from(b['documentKeys'] ?? []).isEmpty
                            ? Text(tr.noneSent, style: TextStyle(fontSize: 13.5, color: kitMuted))
                            : Wrap(spacing: 6, runSpacing: 4, children: [for (final (n, k) in List<String>.from(b['documentKeys'] ?? []).indexed) FileChip(k: k, label: 'Document ${n + 1}')])),
                        if (b['createdAt'] != null) ('Sent in', KitFacts.text(when(b['createdAt']))),
                      ]),
                    ],
                    actions: [
                      KitAction(title: 'Approve this business', primary: true, button: tr.approve, text: 'The account becomes business verified and its limit rises to ₦20m.',
                          onPressed: () async { if (await runAdminAction(context, ref, 'kyb.approve', {'id': b['id']}, sensitive: true, confirmText: tr.approveLimit20m('${b['registeredName']}'))) refresh(); }),
                      KitAction(title: 'Reject this business', danger: true, button: tr.reject, text: 'Marks this business check as failed.',
                          onPressed: () async { if (await runAdminAction(context, ref, 'kyb.reject', {'id': b['id']}, sensitive: true, confirmText: tr.rejectThisBusiness)) refresh(); }),
                    ],
                  ),
              ]),
            ),
          ]);
        }),
      );
  }
}

/// User lookup + account actions (freeze, sign out everywhere). Reached from transactions, KYC, risk.
class UserDetailPage extends ConsumerWidget {
  const UserDetailPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider).value;
    final narrow = MediaQuery.sizeOf(context).width < 480;
    return PageScaffold(
      title: 'Account controls',
      subtitle: 'One customer’s account: restrict it or restore it, manage their store, and see their ID checks.',
      actions: [OutlinedButton.icon(onPressed: () => context.canPop() ? context.pop() : context.go(s?.can('risk.manage') == true ? '/risk' : '/customers/${Uri.encodeComponent(id)}'), icon: const Icon(Icons.close, size: 18), label: Text(tr.close))],
      child: AdminView(view: 'user', params: {'id': id}, builder: (context, d, refresh) {
        final u = Map<String, dynamic>.from(d['user']);
        final st = d['storefront'] == null ? null : Map<String, dynamic>.from(d['storefront']);
        final checks = List<Map>.from(d['verifications']);
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          KitTile(
            icon: Icons.person_outline, tone: toneFor(u['status']),
            title: '${u['name']}',
            trailing: Pill(_accountStatus(u['status']), tone: toneFor(u['status'])),
            child: KitFacts(labelWidth: narrow ? 104 : 160, [
              ('Phone', KitFacts.text('${u['phone'] ?? '—'}')),
              ('Verification level', KitFacts.text(_tiers['${u['tier']}'] ?? codeWords(u['tier']))),
              ('Trust score', KitFacts.text('${u['trust'] ?? '—'}')),
              ('Total traded', KitFacts.text(naira(u['lifetimeVolume']))),
            ]),
          ),
          _gap,
          if (s?.can('account.actions') == true) ...[
            KitTile(
              icon: Icons.shield_outlined,
              title: 'Restrict or restore this account',
              help: 'Use these when an account may be at risk. You will be asked for a reason, which is saved to the audit log.',
              child: Column(children: [
                if (u['status'] != 'FROZEN') KitAction(title: 'Freeze the account', danger: true, button: tr.freezeAccount, text: 'Freezes the account and signs the customer out everywhere.',
                    onPressed: () async { if (await runAdminAction(context, ref, 'user.freeze', {'userId': id}, sensitive: true, confirmText: tr.freezeAccountAndSignOutEverywhere)) refresh(); }),
                if (u['status'] == 'SUSPENDED') KitAction(title: 'End the suspension', button: 'End suspension', text: 'Lets the customer sign in again before the 30 days are up. A second admin must approve.',
                    onPressed: () async { if (await runAdminAction(context, ref, 'user.unfreeze', {'userId': id}, sensitive: true, confirmText: 'End this suspension now? A second admin must approve.')) refresh(); }),
                if (u['status'] == 'FROZEN') KitAction(title: 'Unfreeze the account', button: tr.unfreeze, text: 'Lets the customer use the account again. A second admin must approve.',
                    onPressed: () async { if (await runAdminAction(context, ref, 'user.unfreeze', {'userId': id}, sensitive: true, confirmText: tr.unfreezeNeedsASecondAdmin)) refresh(); }),
                KitAction(title: 'Sign out everywhere', button: 'Sign out', text: 'Ends every session on every device. The customer has to sign in again.',
                    onPressed: () => runAdminAction(context, ref, 'user.signOutAll', {'userId': id}, sensitive: true, confirmText: 'Sign this customer out on every device?')),
              ]),
            ),
            _gap,
          ],
          KitTile(
            icon: Icons.storefront_outlined,
            title: 'Their store',
            help: 'The public shop this customer sells from, if they have one.',
            trailing: st == null ? null : Pill(_accountStatus(st['status']), tone: toneFor(st['status'])),
            child: st == null ? const KitEmpty('This customer has no store.', icon: Icons.info_outline, good: false) : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              KitFacts(labelWidth: narrow ? 104 : 160, [
                ('Store name', KitFacts.text('${st['name']}')),
                ('Web address', KitFacts.text(tr.storefrontHandle(storefrontPublicHost(Uri.base.host), '${st['handle']}'))),
              ]),
              const SizedBox(height: 8),
              if (s?.can('account.actions') == true && st['status'] != 'SUSPENDED') KitAction(title: 'Suspend the store', danger: true, button: 'Suspend store', text: 'Buyers can no longer open the shop or order from it. The seller is told Cleer suspended it.',
                  onPressed: () async { if (await runAdminAction(context, ref, 'store.suspend', {'userId': id}, sensitive: true, confirmText: tr.suspendStorefrontConfirm)) refresh(); }),
              if (s?.can('account.actions') == true && st['status'] == 'SUSPENDED') KitAction(title: 'Restore the store', button: 'Restore store', text: 'The shop comes back paused. The seller can go live again once they meet the shop rules.',
                  onPressed: () async { if (await runAdminAction(context, ref, 'store.restore', {'userId': id}, sensitive: true, confirmText: tr.restoreStorefrontConfirm)) refresh(); }),
            ]),
          ),
          _gap,
          KitTile(
            icon: Icons.badge_outlined,
            title: 'ID checks',
            help: 'Every time this customer tried to verify their identity.',
            child: KitTable(
              columns: const ['ID', 'Result', 'What happened', 'When'], flex: const [3, 3, 6, 2],
              empty: 'This customer has not tried to verify their ID.',
              rows: [
                for (final v in checks)
                  KitTableRow([
                    KitTable.cell('NIN ending ${v['ninLast4'] ?? '••••'}', strong: true),
                    Align(alignment: Alignment.centerLeft, child: Pill(_idStatus(v['status']), tone: toneFor(v['status']))),
                    KitTable.cell(v['status'] == 'VERIFIED' ? 'Verified.' : v['failureReason'] == null ? '—' : _idReason(v['failureReason']), lines: 3),
                    KitTable.cell(when(v['createdAt']), muted: true),
                  ]),
              ],
            ),
          ),
        ]);
      }),
    );
  }
}

/// The site customers' shop links are on, for the console showing them: the testing console (and a local run, which
/// uses the testing backend) shows testing links, every other console shows the live site.
String storefrontPublicHost(String consoleHost) =>
    consoleHost.startsWith('testing') || consoleHost == 'localhost' || consoleHost == '127.0.0.1' ? 'testing.cleerpayments.com' : 'cleerpayments.com';
