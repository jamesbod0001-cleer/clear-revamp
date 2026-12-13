import 'package:cleer_admin/ui/pages/change_name_dialog.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_admin/l10n/tr.dart';

/// The customer page for support staff, in the order they work:
///   1. who this is and the state of sign-in, ID and deliveries at a glance,
///   2. what needs attention, each with its one fix,
///   3. one topic at a time in tabs, always laid out as facts → what you can do → history.
/// The server checks every permission again; the checks here only hide buttons.
class CustomerWorkspace extends StatelessWidget {
  const CustomerWorkspace({super.key, required this.id, required this.journey, required this.stageLabel, required this.revealed, required this.onToggleReveal, required this.onCreateCase, required this.onSuspend});
  final String id, stageLabel;
  final Map journey;
  final bool revealed;
  final VoidCallback onToggleReveal, onSuspend;
  final VoidCallback? onCreateCase;

  @override
  Widget build(BuildContext context) => AdminView(
        view: 'customerSupport',
        params: {'id': id},
        builder: (context, d, refresh) => _Body(page: this, support: Map<String, dynamic>.from(d as Map), refresh: refresh),
      );
}

const _grey = AppColors.grey600;
const _line = AppColors.border;
const _tabs = ['Sign-in', 'ID verification', 'Deliveries', 'Deals & money', 'History'];

Color _toneColor(PillTone t) => switch (t) {
      PillTone.good => AppColors.success,
      PillTone.warn => AppColors.amberText,
      PillTone.bad => AppColors.error,
      PillTone.info => AppColors.secondary,
      PillTone.neutral => AppColors.grey800,
    };

String _words(Object? v) {
  final s = '${v ?? ''}'.replaceAll('_', ' ').toLowerCase();
  return s.isEmpty ? '—' : '${s[0].toUpperCase()}${s.substring(1)}';
}

class _Issue {
  const _Issue(this.tone, this.icon, this.title, this.text, {this.button, this.onPressed, this.hint});
  final PillTone tone;
  final IconData icon;
  final String title, text;
  final String? button, hint;
  final VoidCallback? onPressed;
}

class _Body extends HookConsumerWidget {
  const _Body({required this.page, required this.support, required this.refresh});
  final CustomerWorkspace page;
  final Map<String, dynamic> support;
  final VoidCallback refresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = useTabController(initialLength: _tabs.length);
    useListenable(tabs);
    final s = ref.watch(sessionProvider).value;
    bool can(String p) => s?.can(p) == true;
    final id = page.id;
    final c = Map<String, dynamic>.from(page.journey['customer'] as Map);
    final access = Map<String, dynamic>.from(support['access'] as Map);
    final identity = Map<String, dynamic>.from(support['identity'] as Map);
    final deliveries = List<Map>.from(support['deliveries'] as List)
      ..sort((a, b) => (b['needsAttention'] == true ? 1 : 0) - (a['needsAttention'] == true ? 1 : 0));
    final problems = List<Map>.from(access['problems'] as List);
    final mfa = List<String>.from(access['mfa'] as List);
    List<Map> list(String k) => List<Map>.from(page.journey[k] ?? const []);
    final deals = list('agreements');
    final dealCode = {for (final a in deals) '${a['id']}': '${a['shortCode'] ?? a['id']}'};
    final canOpenDelivery = can('delivery.manage') || can('risk.manage');
    final canAccountControls = can('account.actions') || can('risk.manage');

    Future<void> act(String action, String confirm, [Map<String, dynamic> extra = const {}]) async {
      if (await runAdminAction(context, ref, action, {'userId': id, ...extra}, sensitive: true, confirmText: confirm)) refresh();
    }

    void resetPassword() => act('access.resetPassword', 'Send a password reset code to their verified phone or email? Their current password stops working.');
    Future<void> changeName() async {
      final verified = identity['verified'] == true;
      final next = await askCustomerName(context, currentName: '${c['displayName']}', verified: verified);
      if (next == null) return;
      await act('user.changeName', 'Change the name to ${next.firstName} ${next.lastName}?${verified ? ' A second admin must approve.' : ''}', {'firstName': next.firstName, 'lastName': next.lastName});
    }

    void unlock() => act('identity.unlock', 'Unlock ID verification? Earlier attempts stop counting and they get 3 new tries.');
    void allowRetry() => act('identity.allowRetry', 'Give them 3 new ID tries today? Earlier attempts stop counting.');
    void accountControls() => context.go('/risk/user/${Uri.encodeComponent(id)}');

    // ---- what blocks the customer right now -------------------------------------------------------------------
    const blocking = {
      'RESTRICTED': 'Account is restricted',
      'DISABLED': 'Sign-in is switched off',
      'UNCONFIRMED': 'Sign-up was never finished',
      'RESET_PENDING': 'A password reset is waiting',
      'NO_VERIFIED_CONTACT': 'No verified phone or email',
      'NO_LOGIN': 'No sign-in account',
    };
    final signInBlocks = problems.where((p) => blocking.containsKey(p['code'])).toList();
    final attention = deliveries.where((x) => x['needsAttention'] == true).toList();
    final issues = <_Issue>[
      for (final p in signInBlocks)
        _Issue(p['code'] == 'RESET_PENDING' ? PillTone.warn : PillTone.bad, Icons.lock_person_outlined, blocking[p['code']]!, '${p['text']}',
            button: p['code'] == 'RESET_PENDING' && can('account.access') && access['canSendReset'] == true
                ? 'Send a new code'
                : (p['code'] == 'RESTRICTED' || p['code'] == 'DISABLED') && canAccountControls ? 'Account controls' : null,
            onPressed: p['code'] == 'RESET_PENDING' ? resetPassword : accountControls),
      if (identity['locked'] == true)
        _Issue(PillTone.bad, Icons.badge_outlined, 'ID verification is locked', 'They failed 5 times in 7 days and cannot try again until it is unlocked.',
            button: can('kyc.review') ? 'Unlock' : null, onPressed: unlock, hint: can('kyc.review') ? null : 'Ask an ID reviewer or supervisor to unlock it.')
      else if (identity['inReviewId'] != null)
        _Issue(PillTone.warn, Icons.badge_outlined, 'ID check is waiting for review', 'A reviewer must approve or reject their latest attempt.',
            button: can('kyc.review') ? 'Open the review' : null, onPressed: () => context.go('/verification'))
      else if (identity['verified'] != true && identity['decision'] == 'REVIEW')
        _Issue(PillTone.warn, Icons.badge_outlined, 'Used all 3 ID tries today', 'They cannot verify until tomorrow. Look at the attempts: if the ID service was at fault, give them new tries.',
            button: can('kyc.review') ? 'Allow another try' : null, onPressed: allowRetry, hint: can('kyc.review') ? null : 'Ask an ID reviewer or supervisor.'),
      for (final x in attention)
        _Issue(x['status'] == 'ISSUE' || x['status'] == 'FAILED' ? PillTone.bad : PillTone.warn, Icons.local_shipping_outlined,
            'Delivery ${x['shortCode'] ?? ''}: ${x['stale'] == true && x['issue'] == null ? 'no update for over 2 days' : '${x['statusText']}'.toLowerCase()}',
            (x['issue'] as Map?)?['note'] != null ? '${(x['issue'] as Map)['note']}' : 'Last update: ${_words((x['lastEvent'] as Map?)?['type'])} ${when((x['lastEvent'] as Map?)?['at'])}',
            button: canOpenDelivery ? 'Open delivery' : null, onPressed: () => context.go('/deliveries/${x['id']}')),
    ];

    // ---- at-a-glance tiles --------------------------------------------------------------------------------------
    final signInTone = signInBlocks.isEmpty ? PillTone.good : signInBlocks.any((p) => p['code'] != 'RESET_PENDING') ? PillTone.bad : PillTone.warn;
    final idTone = identity['verified'] == true ? PillTone.good : identity['locked'] == true ? PillTone.bad : identity['inReviewId'] != null ? PillTone.warn : PillTone.neutral;
    final tiles = [
      (0, Icons.login, 'Sign-in', signInBlocks.isEmpty ? 'Can sign in' : blocking[signInBlocks.first['code']]!, signInTone),
      (1, Icons.badge_outlined, 'ID verification', identity['verified'] == true ? 'Verified' : identity['locked'] == true ? 'Locked' : identity['inReviewId'] != null ? 'Waiting for review' : (identity['attempts'] as List).isEmpty ? 'Not started' : 'Not verified', idTone),
      (2, Icons.local_shipping_outlined, 'Deliveries', deliveries.isEmpty ? 'None' : attention.isEmpty ? '${deliveries.length} · all fine' : '${attention.length} of ${deliveries.length} need attention', deliveries.isEmpty ? PillTone.neutral : attention.isEmpty ? PillTone.good : PillTone.bad),
    ];

    final name = '${c['displayName']}';
    final header = _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 14, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          CircleAvatar(radius: 22, backgroundColor: AppColors.surfaceSoft, child: Text(name.replaceAll(RegExp(r'[^A-Za-z ]'), '').trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join(), style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.grey800))),
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              Pill(page.stageLabel),
            ]),
            const SizedBox(height: 2),
            Text('${c['email'] ?? 'No email'}  ·  ${c['phoneNumber'] ?? 'No phone'}  ·  Customer since ${when(c['createdAt'])}', style: const TextStyle(color: _grey)),
            SelectableText('Customer ID: $id', style: const TextStyle(fontSize: 11, color: _grey)),
          ]),
        ]),
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, box) {
          final narrow = box.maxWidth < 640;
          final cells = [
            for (final (i, icon, label, state, tone) in tiles)
              _Tile(icon: icon, label: label, state: state, tone: tone, selected: tabs.index == i, onTap: () => tabs.animateTo(i)),
          ];
          return narrow
              ? Column(children: [for (final t in cells) Padding(padding: const EdgeInsets.only(bottom: 8), child: t)])
              : Row(children: [for (final (i, t) in cells.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: t)]]);
        }),
        const SizedBox(height: 6),
        Wrap(spacing: 4, children: [
          if (can('pii.reveal')) TextButton.icon(onPressed: page.onToggleReveal, icon: Icon(page.revealed ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 16), label: Text(page.revealed ? 'Hide contact details' : 'Reveal contact details')),
          if (page.onCreateCase != null) TextButton.icon(onPressed: page.onCreateCase, icon: const Icon(Icons.support_agent, size: 16), label: Text(tr.createSupportCase)),
          if (can('account.actions') && c['accountStatus'] != 'SUSPENDED') TextButton.icon(onPressed: page.onSuspend, icon: const Icon(Icons.block, size: 16), label: Text(tr.suspendAccount)),
          if (canAccountControls) TextButton.icon(onPressed: accountControls, icon: const Icon(Icons.shield_outlined, size: 16), label: Text(tr.accountRiskControls)),
        ]),
      ]),
    );

    final needs = _Card(
      title: issues.isEmpty ? 'Nothing needs attention' : 'Needs attention (${issues.length})',
      titleIcon: issues.isEmpty ? Icons.check_circle_outline : Icons.error_outline,
      titleColor: issues.isEmpty ? AppColors.success : AppColors.error,
      child: issues.isEmpty
          ? Text(tr.signInWorksIdVerificationIs, style: TextStyle(color: _grey))
          : Column(children: [
              for (final (i, x) in issues.indexed) ...[
                if (i > 0) const Divider(height: 18, color: _line),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 1, right: 10), child: Icon(x.icon, size: 20, color: _toneColor(x.tone))),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(x.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(x.text, style: const TextStyle(color: _grey)),
                    if (x.hint != null) Text(x.hint!, style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                  ])),
                  if (x.button != null) Padding(padding: const EdgeInsets.only(left: 12), child: FilledButton(onPressed: x.onPressed, child: Text(x.button!))),
                ]),
              ],
            ]),
    );

    // ---- tabs ---------------------------------------------------------------------------------------------------
    Widget signInTab() => _Card(
          title: 'Sign-in',
          trailing: Pill(tiles[0].$4, tone: signInTone),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Facts([
              ('Login', switch (access['status']) { 'CONFIRMED' => 'Set up and working', 'UNCONFIRMED' => 'Sign-up not finished', 'RESET_REQUIRED' => 'Password reset waiting', 'FORCE_CHANGE_PASSWORD' => 'Must set a new password', 'NOT_FOUND' => 'No sign-in account', _ => _words(access['status']) }),
              ('Account', '${_words(access['accountStatus'])}${access['suspendedUntil'] != null ? ' until ${when(access['suspendedUntil'])}' : ''}'),
              ('Phone', '${c['phoneNumber'] ?? 'None'} — ${access['phoneVerified'] == true ? 'verified' : 'not verified'}'),
              ('Email', '${c['email'] ?? 'None'} — ${access['emailVerified'] == true ? 'verified' : 'not verified'}'),
              ('Two-step sign-in', mfa.isEmpty ? 'Off' : 'On (${mfa.map((m) => m == 'AUTHENTICATOR' ? 'authenticator app' : 'SMS').join(', ')})'),
              ('Registered', when(access['createdAt'] ?? c['createdAt'])),
              if (access['lastChangedAt'] != null) ('Last account change', when(access['lastChangedAt'])),
            ]),
            const _Sub('What you can do'),
            if (can('account.access')) ...[
              _Action('Send password reset code', access['canSendReset'] == true ? 'Sends a code to their verified phone or email. Their current password stops working, and they choose a new one with "Forgot password".' : 'Not possible: they have no verified phone or email, or the account is restricted.',
                  button: 'Send code', onPressed: access['canSendReset'] == true ? resetPassword : null),
              _Action('Change name', identity['verified'] == true ? 'For a name that is wrong on the account. It came from their ID check, so a second admin must approve.' : 'Corrects a misspelt or wrong name. Confirm who they are first.',
                  button: 'Change', outlined: true, onPressed: access['accountStatus'] == 'CLOSED' ? null : changeName),
              _Action('Sign out everywhere', 'Ends every session on every device. They sign in again with their password.', button: 'Sign out', onPressed: () => act('user.signOutAll', 'Sign them out on every device?')),
            ],
            if (can('account.actions') && mfa.isNotEmpty)
              _Action('Clear two-step sign-in', 'For a customer who lost the phone or app. Confirm who they are first. A second admin must approve.', button: 'Clear', outlined: true,
                  onPressed: () => act('access.clearMfa', 'Turn off two-step sign-in? Only do this after confirming who they are. A second admin must approve.')),
            if (canAccountControls) _Action('Freeze, unfreeze or suspend', 'Account & risk controls for this customer.', button: 'Open', outlined: true, onPressed: accountControls),
            if (!can('account.access') && !canAccountControls) Text(tr.yourRoleCanSeeThisBut, style: TextStyle(color: _grey)),
            const SizedBox(height: 8),
            Text(tr.aVerifiedEmailDoesNotVerify, style: TextStyle(fontSize: 12, color: _grey)),
          ]),
        );

    final attempts = List<Map>.from(identity['attempts'] as List);
    final canRevoke = can('kyc.review') && (identity['verified'] == true || identity['holdsIdClaim'] == true) && identity['tier'] != 'BUSINESS';
    Widget idTab() => _Card(
          title: 'ID verification',
          trailing: Pill(tiles[1].$4, tone: idTone),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${identity['summary']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            _Facts([
              ('Level', switch (identity['tier']) { 'NIN' => 'ID verified', 'BUSINESS' => 'Business verified', _ => 'Phone only' }),
              if (identity['verified'] != true && identity['locked'] != true) ('Attempts left today', '${identity['attemptsLeft']} of 3'),
              if (identity['lockedAt'] != null) ('Locked', when(identity['lockedAt'])),
              if (identity['unlockedAt'] != null) ('Last unlocked', when(identity['unlockedAt'])),
              ('Holds an ID number', identity['holdsIdClaim'] == true ? 'Yes — no other account can use it' : 'No'),
            ]),
            const _Sub('What you can do'),
            if (can('kyc.review') && identity['locked'] == true) _Action('Unlock verification', 'Earlier attempts stop counting and they get 3 new tries.', button: 'Unlock', onPressed: unlock),
            if (can('kyc.review') && identity['inReviewId'] != null) _Action('Review their latest attempt', 'Approve or reject it in ID & CAC.', button: 'Open the review', onPressed: () => context.go('/verification')),
            if (canRevoke)
              _Action('Remove verification', 'Puts the account back to phone level and frees the ID number, for a wrong or shared verification. A second admin must approve.', button: 'Remove', outlined: true,
                  onPressed: () => act('identity.revoke', 'Remove this ID verification? The account goes back to phone level and the ID number is freed. A second admin must approve.')),
            if (can('kyc.review') && identity['tier'] == 'BUSINESS')
              _Action('Remove business verification', 'For a business that should not have been approved. The account goes back to its ID level and the “Registered business” badge comes off. A second admin must approve.', button: 'Remove', outlined: true,
                  onPressed: () => act('kyb.revoke', 'Remove this business verification? The account goes back to its ID level and loses the “Registered business” badge. A second admin must approve.')),
            if (!((can('kyc.review') && (identity['locked'] == true || identity['inReviewId'] != null || identity['tier'] == 'BUSINESS')) || canRevoke))
              Text(identity['locked'] == true ? 'Ask an ID reviewer or supervisor to unlock it.' : identity['verified'] == true ? 'Nothing to do: they are verified.' : identity['decision'] == 'REVIEW' ? 'They can try again tomorrow, or use “Allow another try” above.' : 'Nothing to do here. They can try again in the app.', style: const TextStyle(color: _grey)),
            _Sub('Attempts (${attempts.length})'),
            if (attempts.isEmpty) Text(tr.theyHaveNotTriedYet, style: TextStyle(color: _grey)),
            if (attempts.isNotEmpty)
              _Table(columns: const ['When', 'ID', 'Result', 'What happened'], flex: const [2, 1, 2, 7], rows: [
                for (final a in attempts)
                  _TableRow([
                    Text(when(a['createdAt'])),
                    Text('${a['idType']}'),
                    Align(alignment: Alignment.centerLeft, child: Pill(a['status'] == 'MANUAL_REVIEW' ? 'In review' : _words(a['status']), tone: toneFor('${a['status']}'))),
                    Text('${a['reasonText'] ?? '—'}${a['reviewNote'] != null ? '\nReviewer note: ${a['reviewNote']}' : ''}'),
                  ]),
              ]),
          ]),
        );

    Widget deliveriesTab() => _Card(
          title: 'Deliveries (${deliveries.length})',
          trailing: deliveries.isEmpty ? null : Pill(tiles[2].$4, tone: tiles[2].$5),
          child: deliveries.isEmpty
              ? Text(tr.noDeliveriesOnTheirDeals, style: TextStyle(color: _grey))
              : _Table(columns: const ['Deal', 'They are', 'Status', 'Carried by', 'Last update', ''], flex: const [2, 2, 5, 3, 3, 2], rows: [
                  for (final x in deliveries)
                    _TableRow([
                      Text('${x['shortCode'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(x['role'] == 'BUYER' ? 'Buyer' : 'Seller'),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Pill('${x['statusText']}', tone: toneFor('${x['status']}')),
                        if (x['issue'] != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${(x['issue'] as Map)['note'] ?? _words((x['issue'] as Map)['type'])}', style: const TextStyle(color: AppColors.error))),
                        if (x['stale'] == true) Padding(padding: EdgeInsets.only(top: 4), child: Text(tr.noUpdateForOver2Days, style: TextStyle(color: AppColors.amberText))),
                      ]),
                      Text([_words(x['method']), if (x['provider'] != null) _words(x['provider']), if (x['riderName'] != null) '${x['riderName']}', if (x['waybillNumber'] != null) 'Waybill ${x['waybillNumber']}'].join('\n')),
                      Text(x['lastEvent'] == null ? '—' : '${_words((x['lastEvent'] as Map)['type'])}\n${when((x['lastEvent'] as Map)['at'])}'),
                      can('delivery.manage')
                          ? Align(alignment: Alignment.centerLeft, child: TextButton(
                              onPressed: () async {
                                final note = await _askNote(context);
                                if (note != null && context.mounted && await runAdminAction(context, ref, 'delivery.note', {'shipmentId': x['id'], 'note': note})) refresh();
                              },
                              child: Text(tr.addNote)))
                          : const SizedBox.shrink(),
                    ], onTap: canOpenDelivery ? () => context.go('/deliveries/${x['id']}') : null),
                ]),
        );

    Widget money(String title, String key, {bool amount = true}) {
      final rows = list(key);
      if (rows.isEmpty) return const SizedBox.shrink();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Sub('$title (${rows.length})'),
        _Table(columns: ['Deal', 'Status', if (amount) 'Amount', 'Date'], flex: [3, 3, if (amount) 3, 3], rows: [
          for (final r in rows)
            _TableRow([
              Text(dealCode['${r['agreementId']}'] ?? '—', style: const TextStyle(fontWeight: FontWeight.w600)),
              Align(alignment: Alignment.centerLeft, child: Pill(_words(r['status']), tone: toneFor('${r['status']}'))),
              if (amount) Text(r['amount'] is num ? naira(r['amount']) : '—'),
              Text(when(r['createdAt'])),
            ], onTap: key == 'disputes'
                ? (['support.reply', 'dispute.decide', 'refund.issue', 'risk.manage'].any(can) ? () => context.go('/disputes/${r['id']}') : null)
                : () => context.go('/transactions/${r['agreementId']}')),
        ]),
      ]);
    }

    final volume = Map.from(page.journey['volume'] ?? const {});
    final referrals = list('referrals');
    final emptyMoney = ['payments', 'payouts', 'refunds', 'disputes'].where((k) => list(k).isEmpty).map((k) => k).toList();
    Widget dealsTab() => _Card(
          title: 'Deals & money',
          trailing: volume['lifetimeVolume'] is num ? Text(tr.lifetime('${naira(volume['lifetimeVolume'])}', '${volume['reservedVolume'] is num && volume['reservedVolume'] > 0 ? '  ·  In progress ${naira(volume['reservedVolume'])}' : ''}'), style: const TextStyle(color: _grey)) : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Sub('Deals (${deals.length})', first: true),
            if (deals.isEmpty) Text(tr.noDealsYet, style: TextStyle(color: _grey)),
            if (deals.isNotEmpty)
              _Table(columns: const ['Deal', 'They are', 'Status', 'Amount', 'Created'], flex: const [3, 2, 3, 3, 3], rows: [
                for (final a in deals)
                  _TableRow([
                    Text('${a['shortCode'] ?? a['id']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(a['role'] == 'BUYER' ? 'Buyer' : 'Seller'),
                    Align(alignment: Alignment.centerLeft, child: Pill(_words(a['status']), tone: toneFor('${a['status']}'))),
                    Text(a['amount'] is num ? naira(a['amount']) : '—'),
                    Text(when(a['createdAt'])),
                  ], onTap: () => context.go('/transactions/${a['id']}')),
              ]),
            money('Payments in', 'payments'),
            money('Payouts', 'payouts'),
            money('Refunds', 'refunds'),
            money('Disputes', 'disputes', amount: false),
            if (referrals.isNotEmpty) ...[
              _Sub('Referral rewards (${referrals.length})'),
              _Table(columns: const ['Status', 'Reward', 'Date'], flex: const [3, 3, 3], rows: [
                for (final r in referrals) _TableRow([Align(alignment: Alignment.centerLeft, child: Pill(_words(r['status']))), Text(r['rewardAmount'] is num ? naira(r['rewardAmount']) : '—'), Text(when(r['createdAt']))]),
              ]),
            ],
            if (emptyMoney.isNotEmpty || referrals.isEmpty)
              Padding(padding: const EdgeInsets.only(top: 12), child: Text(tr.noneYet('${[...emptyMoney.map((k) => k == 'payments' ? 'payments in' : k), if (referrals.isEmpty) 'referral rewards'].join(', ')}'), style: const TextStyle(fontSize: 12, color: _grey))),
          ]),
        );

    final cases = list('support'), timeline = list('timeline');
    Widget historyTab() => _Card(
          title: 'History',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Sub('Support cases (${cases.length})', first: true),
            if (cases.isEmpty) Text(tr.noInAppSupportCases, style: TextStyle(color: _grey)),
            if (cases.isNotEmpty)
              _Table(columns: const ['Subject', 'Status', 'Opened'], flex: const [6, 3, 3], rows: [
                for (final r in cases)
                  _TableRow([Text('${r['subject']}', style: const TextStyle(fontWeight: FontWeight.w600)), Align(alignment: Alignment.centerLeft, child: Pill(_words(r['status']), tone: toneFor('${r['status']}'))), Text(when(r['createdAt']))],
                      onTap: can('support.reply') ? () => context.go('/support/${r['id']}') : null),
              ]),
            _Sub('Timeline (${timeline.length})'),
            if (timeline.isEmpty) Text(tr.nothingRecordedYet, style: TextStyle(color: _grey)),
            if (timeline.isNotEmpty)
              _Table(columns: const ['When', 'What happened', 'Deal'], flex: const [3, 6, 3], rows: [
                for (final r in timeline)
                  _TableRow([
                    Text(when(r['createdAt'])),
                    Text(r['kind'] == 'AGREEMENT' ? 'Deal moved from ${'${r['title']}'.split(' → ').map((w) => _words(w).toLowerCase()).join(' to ')}' : '${r['title']}'),
                    Text(r['kind'] == 'AGREEMENT' ? dealCode['${r['entityId']}'] ?? '—' : '—'),
                  ], onTap: r['kind'] == 'AGREEMENT' ? () => context.go('/transactions/${r['entityId']}') : null),
              ]),
            const SizedBox(height: 10),
            Text(tr.onlyRecordedEventsAreShownPast, style: TextStyle(fontSize: 12, color: _grey)),
          ]),
        );

    final counts = [null, null, deliveries.length, deals.length, cases.length + timeline.length];
    return ListView(children: [
      header,
      const SizedBox(height: 12),
      needs,
      const SizedBox(height: 8),
      TabBar(
        controller: tabs,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        dividerColor: _line,
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
        tabs: [for (final (i, t) in _tabs.indexed) Tab(text: counts[i] == null ? t : '$t (${counts[i]})')],
      ),
      const SizedBox(height: 12),
      switch (tabs.index) { 0 => signInTab(), 1 => idTab(), 2 => deliveriesTab(), 3 => dealsTab(), _ => historyTab() },
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 24),
        child: Row(children: [
          Expanded(child: Text(tr.checked('${when(support['snapshotAt'])}'), style: const TextStyle(fontSize: 12, color: _grey))),
          TextButton.icon(onPressed: refresh, icon: const Icon(Icons.refresh, size: 16), label: Text(tr.refresh)),
        ]),
      ),
    ]);
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.title, this.trailing, this.titleIcon, this.titleColor});
  final Widget child;
  final String? title;
  final Widget? trailing;
  final IconData? titleIcon;
  final Color? titleColor;
  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (title != null) ...[
              Row(children: [
                if (titleIcon != null) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(titleIcon, size: 20, color: titleColor)),
                Expanded(child: Text(title!, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: titleColor))),
                if (trailing != null) trailing!,
              ]),
              const SizedBox(height: 12),
            ],
            child,
          ]),
        ),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.state, required this.tone, required this.selected, required this.onTap});
  final IconData icon;
  final String label, state;
  final PillTone tone;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final color = _toneColor(tone);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: selected ? color : _line, width: selected ? 1.5 : 1), color: Colors.white),
        child: Row(children: [
          Container(width: 36, height: 36, decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle), child: Icon(icon, size: 18, color: color)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 12, color: _grey)),
            Text(state, style: TextStyle(fontWeight: FontWeight.w700, color: tone == PillTone.neutral ? null : color)),
          ])),
        ]),
      ),
    );
  }
}

/// Small section heading inside a card.
class _Sub extends StatelessWidget {
  const _Sub(this.text, {this.first = false});
  final String text;
  final bool first;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: first ? 0 : 18, bottom: 8),
        child: Text(text.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: _grey)),
      );
}

/// Label / value pairs, aligned in two columns.
class _Facts extends StatelessWidget {
  const _Facts(this.rows);
  final List<(String, String)> rows;
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 150, child: Text(label, style: const TextStyle(color: _grey))),
              Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w500))),
            ]),
          ),
      ]);
}

/// One thing staff can do: what it is, what it does, and its button.
class _Action extends StatelessWidget {
  const _Action(this.title, this.text, {required this.button, required this.onPressed, this.outlined = false});
  final String title, text, button;
  final VoidCallback? onPressed;
  final bool outlined;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(text, style: const TextStyle(fontSize: 12, color: _grey)),
          ])),
          const SizedBox(width: 12),
          outlined ? OutlinedButton(onPressed: onPressed, child: Text(button)) : FilledButton.tonal(onPressed: onPressed, child: Text(button)),
        ]),
      );
}

class _TableRow {
  const _TableRow(this.cells, {this.onTap});
  final List<Widget> cells;
  final VoidCallback? onTap;
}

/// A plain table with a header row. On a phone each row becomes a small labelled block.
class _Table extends StatelessWidget {
  const _Table({required this.columns, required this.rows, required this.flex});
  final List<String> columns;
  final List<int> flex;
  final List<_TableRow> rows;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final clickable = rows.any((r) => r.onTap != null);
        if (box.maxWidth < 640) {
          return Column(children: [
            for (final r in rows)
              InkWell(
                onTap: r.onTap,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final (i, cell) in r.cells.indexed)
                      Padding(padding: const EdgeInsets.only(bottom: 3), child: columns[i].isEmpty ? cell : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 110, child: Text(columns[i], style: const TextStyle(fontSize: 12, color: _grey))), Expanded(child: cell)])),
                  ]),
                ),
              ),
          ]);
        }
        Widget line(List<Widget> cells) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (i, cell) in cells.indexed) Expanded(flex: flex[i], child: Padding(padding: const EdgeInsets.only(right: 12), child: cell)),
              if (clickable) const SizedBox(width: 20),
            ]);
        return Column(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(8)),
            child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _grey), child: line([for (final c in columns) Text(c)])),
          ),
          for (final r in rows)
            InkWell(
              onTap: r.onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _line))),
                child: Stack(children: [
                  line(r.cells),
                  if (r.onTap != null) const Positioned(right: 0, top: 0, bottom: 0, child: Icon(Icons.chevron_right, size: 18, color: _grey)),
                ]),
              ),
            ),
        ]);
      });
}

Future<String?> _askNote(BuildContext context) async {
  final c = TextEditingController();
  final note = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(tr.addADeliveryNote),
      content: SizedBox(width: 420, child: TextField(controller: c, autofocus: true, maxLines: 3, maxLength: 500, decoration: const InputDecoration(hintText: 'What you checked or agreed with the customer, courier or rider'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(tr.cancel)),
        FilledButton(onPressed: () { final v = c.text.trim(); if (v.length >= 3) Navigator.pop(d, v); }, child: Text(tr.addNote)),
      ],
    ),
  );
  c.dispose();
  return note;
}
