import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/security/check_seller/check_seller_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/widgets/on_mint.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

const _page = AppColors.surfaceMuted, _ink = AppColors.grey1000, _navy = AppColors.secondary, _grey = AppColors.grey600, _line = AppColors.border, _hair = AppColors.surfaceSoft;
TextStyle _t(double size, {FontWeight w = FontWeight.w400, Color c = _ink, double? h, double? ls}) => TextStyle(fontSize: size, fontWeight: w, color: c, height: h, letterSpacing: ls);

typedef _Result = ({String kind, String title, String body, List<(String, String)> rows});

/// Scam shield (prototype screen "shield"): check a person, see which payment alerts are real, and what always protects you.
/// [publicChecker] is the free page at /check: the checker only, no sign-in.
class ScamShieldScreen extends HookConsumerWidget {
  const ScamShieldScreen({super.key, this.publicChecker = false});
  final bool publicChecker;

  static const _guestResults = <String, _Result>{
    '0803 123 4567': (kind: 'clean', title: 'No reports found', body: 'ID verified with completed deals on Cleer. Still pay only through Cleer.', rows: [('Name on Cleer', 'Tunde B.'), ('On Cleer since', 'Mar 2024'), ('ID', 'Verified'), ('Completed', '34 transactions'), ('Scam reports', '0')]),
    '0123456789 · OPay': (kind: 'bad', title: '7 scam reports', body: 'Do not pay or ship to this person outside Cleer. If they send a Cleer link, check it in Verify a link first.', rows: [('On Cleer', 'No account found'), ('Scam reports', '7 in the last 90 days'), ('Last reported', '2 Nov 2026')]),
    '@quickgadgets_ng': (kind: 'fresh', title: 'New, no history yet', body: 'ID verified, but no completed sales. Pay through Cleer and inspect before you release.', rows: [('Name on Cleer', 'Quick G.'), ('On Cleer since', 'Nov 2026'), ('ID', 'Verified'), ('Completed', '0 transactions'), ('Scam reports', '0')]),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = useState('check');
    final q = useTextEditingController();
    final busy = useState(false);
    final result = useState<_Result?>(null);
    final reported = useState(false);
    final offApp = useState<String?>(null);
    final guest = ref.watch(guestModeProvider);
    final signedIn = ref.watch(authUseCaseProvider).value?.currentUserAuthIdentity != null;
    final host = AppConfig.publicHost;
    void toast(String m) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));

    Future<void> run() async {
      final text = q.text.trim();
      if (text.isEmpty) return toast('Enter a phone, account or @handle');
      FocusScope.of(context).unfocus();
      reported.value = false;
      // Only the three examples offered under "Try" are samples; anything typed gets the real check.
      if (guest && _guestResults.containsKey(text)) {
        result.value = _guestResults[text];
        return;
      }
      busy.value = true;
      try {
        final repo = ref.read(growthRepositoryProvider);
        final r = (signedIn ? await runGrowth(repo, 'scamCheck', {'q': text}) : await runPublic(repo, 'scamCheck', {'q': text})) as Map;
        if (!context.mounted) return;
        result.value = (
          kind: '${r['kind']}', title: '${r['title']}', body: '${r['body']}',
          rows: [for (final row in r['rows'] as List? ?? const []) ('${(row as List)[0]}', '${row[1]}')],
        );
      } catch (e) {
        if (context.mounted) toast(failureText(e));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> report() async {
      if (guest) return guestGuard(context, ref, () {});
      if (!signedIn) {
        toast(tr.scamReportLogInFirst);
        return LoginRoute(redirectTo: publicChecker ? '/check' : '/shield').go(context);
      }
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'scamReport', {'q': q.text.trim()});
        if (!context.mounted) return;
        reported.value = true;
        toast('Report added · thanks for protecting others');
      } catch (e) {
        if (context.mounted) toast(failureText(e));
      }
    }

    final tabs = [('check', 'Check a person'), if (!publicChecker) ('alert', 'Payment alerts'), if (!publicChecker) ('prot', 'Your protection')];
    return Scaffold(
      backgroundColor: _page,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 28), children: [
              Row(children: [
                _Tap(
                  onTap: () => Navigator.of(context).canPop() ? Navigator.of(context).pop() : HomeRoute().go(context),
                  radius: 12, color: Colors.white, border: _line,
                  child: const SizedBox(width: 40, height: 40, child: Center(child: PhosphorIcon(PhosphorIconsRegular.arrowLeft, size: 20, color: _ink))),
                ),
                const SizedBox(width: 12),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.scamShield, style: _t(20, w: FontWeight.w600, ls: -.2, h: 1.3)),
                  Text(tr.protectionForBuyersAndSellers, style: _t(12, c: _grey, h: 1.3)),
                ]),
              ]),
              if (tabs.length > 1) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    for (final (i, tb) in tabs.indexed) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        child: _Tap(
                          onTap: () => tab.value = tb.$1,
                          radius: 9, color: tab.value == tb.$1 ? Colors.white : Colors.transparent,
                          child: SizedBox(height: 34, child: Center(child: Text(tb.$2, maxLines: 1, style: _t(12, w: FontWeight.w600, c: tab.value == tb.$1 ? AppColors.brandDeep : _grey)))),
                        ),
                      ),
                    ],
                  ]),
                ),
              ],
              const SizedBox(height: 14),
              if (tab.value == 'check') ...[
                Text(tr.beforeYouPayOrShipCheck, style: _t(13, c: AppColors.grey700, h: 1.5)),
                const SizedBox(height: 14),
                Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.brandLine, width: 2)),
                  child: TextField(
                    controller: q,
                    maxLength: 60,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => run(),
                    onChanged: (_) => result.value = null,
                    style: _t(15),
                    decoration: InputDecoration(isCollapsed: true, filled: false, counterText: '', border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                        hintText: 'Phone, account number or @handle', hintStyle: _t(15, c: AppColors.grey400)),
                  ),
                ),
                if (guest) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(tr.tryLabel, style: _t(11, c: AppColors.grey500)),
                    for (final s in const [('Verified seller', '0803 123 4567'), ('Reported account', '0123456789 · OPay'), ('New store', '@quickgadgets_ng')])
                      _Tap(
                        onTap: () { q.text = s.$2; result.value = null; },
                        radius: 20, color: Colors.white, border: AppColors.brandLine,
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), child: Text(s.$1, style: _t(11, w: FontWeight.w600, c: AppColors.brandDeep))),
                      ),
                  ]),
                ],
                const SizedBox(height: 14),
                _Tap(
                  onTap: busy.value ? null : run,
                  radius: 14, color: AppColors.primary,
                  child: SizedBox(
                    height: 50,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      if (busy.value) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _navy)) else const PhosphorIcon(PhosphorIconsBold.magnifyingGlass, size: 16, color: _navy),
                      const SizedBox(width: 8),
                      Text(tr.checkReports, style: _t(15, w: FontWeight.w600, c: _navy)),
                    ]),
                  ),
                ),
                const SizedBox(height: 14),
                _Tap(
                  onTap: () => shareText(context, 'Check a seller, phone number or account before you pay. Free on Cleer: ${AppConfig.publicBaseUrl}/check'),
                  radius: 14, color: Colors.white, border: _line,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      const PhosphorIcon(PhosphorIconsFill.globe, size: 20, color: _navy),
                      const SizedBox(width: 10),
                      Expanded(child: Text(tr.shareTheFreeCheckerCheck('$host'), style: _t(13, w: FontWeight.w600))),
                      const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: AppColors.grey300),
                    ]),
                  ),
                ),
                const SizedBox(height: 10),
                _Tap(
                  key: const Key('shield-check-seller'),
                  onTap: () => CheckSellerScreen.open(context),
                  radius: 14, color: Colors.white, border: _line,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 20, color: _navy),
                      const SizedBox(width: 10),
                      Expanded(child: Text(tr.buy2CheckSellerEntry, style: _t(13, w: FontWeight.w600))),
                      const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: AppColors.grey300),
                    ]),
                  ),
                ),
                if (result.value case final r?) ...[
                  const SizedBox(height: 14),
                  _ResultCard(r: r, reported: reported.value, onReport: report),
                ],
                // The free page (/check): what people reported this week, then a way to pay safely. Counts come from
                // real reports (server scamWeek); with none this week, the card is left out.
                if (publicChecker) ...[
                  if (ref.watch(scamWeekProvider).value case final w? when w.reports > 0) ...[const SizedBox(height: 14), ScamWeekCard(week: w)],
                  if (!signedIn) ...[
                    const SizedBox(height: 14),
                    _Card(
                      radius: 16,
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(tr.ckxBuyingFromStranger, style: _t(14, w: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(tr.ckxBuyingFromStrangerSub, style: _t(13, c: _grey, h: 1.45)),
                        const SizedBox(height: 12),
                        _Tap(
                          key: const Key('check-pay-safely'),
                          onTap: () => CreateAccountRoute().push(context),
                          radius: 12, color: _navy,
                          child: SizedBox(height: 46, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            const PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 18, color: AppColors.primary),
                            const SizedBox(width: 8),
                            Text(tr.ckxPaySafely, style: _t(15, w: FontWeight.w600, c: Colors.white)),
                          ])),
                        ),
                      ]),
                    ),
                  ],
                ],
              ],
              if (tab.value == 'alert') ..._alerts(context, ref, guest, offApp),
              if (tab.value == 'prot') ..._protection(),
            ]),
          ),
        ),
      ),
    );
  }

  List<Widget> _alerts(BuildContext context, WidgetRef ref, bool guest, ValueNotifier<String?> offApp) {
    final me = ref.watch(userProfileProvider).value?.id;
    final money = NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0);
    // Orders where this person is the seller: the only place to see whether a buyer has really paid.
    final mine = guest
        ? const <Agreement>[]
        : (ref.watch(userOngoingAgreementsProvider).value ?? const <Agreement>[]).where((a) => (a.recipientId ?? a.recipient?.id) == me).take(6).toList();
    final rows = guest
        ? const [(true, 'iPhone 15 Pro Max · #K7P2QX', '₦250,000 confirmed by Cleer', null as String?), (false, 'Nike Air Max 90 · #B8QW2N', 'Nothing received. The alert is fake. Don’t ship.', null as String?)]
        : [
            for (final a in mine)
              (
                const {AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.processingRelease, AgreementStatus.disputed}.contains(a.status),
                '${a.description.split(',').first.split('\n').first} · #${a.shortCode}',
                const {AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.processingRelease, AgreementStatus.disputed}.contains(a.status)
                    ? '${money.format(a.amount)} confirmed by Cleer'
                    : 'Nothing received yet. Any alert you got is not from Cleer. Don’t ship.',
                a.id,
              ),
          ];
    return [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: HeroCard.decoration(radius: 18),
        child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.ignoreTheAlertCheckCleer, style: _t(16, w: FontWeight.w600, c: AppColors.onHero)),
          const SizedBox(height: 8),
          Text(tr.smsAlertsBankEmailsAndWhatsapp, style: _t(13, c: AppColors.onHeroSoft, h: 1.5)),
        ])),
      ),
      const SizedBox(height: 14),
      _Card(
        radius: 16,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12), child: Text(tr.buyerSaysIDonPayCheck, style: _t(13, w: FontWeight.w600))),
          Container(height: 1, color: _hair),
          if (rows.isEmpty) Padding(padding: const EdgeInsets.all(14), child: Text(tr.youHaveNoOrdersWaitingOn, style: _t(12, c: _grey, h: 1.45))),
          for (final r in rows)
            InkWell(
              onTap: r.$4 == null ? null : () => AgreementDetailsRoute(id: r.$4!).push(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: _page))),
                child: Row(children: [
                  PhosphorIcon(r.$1 ? PhosphorIconsFill.lockSimple : PhosphorIconsFill.xCircle, size: 22, color: r.$1 ? AppColors.success : AppColors.error),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13, w: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(r.$3, style: _t(12, c: _grey)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: r.$1 ? AppColors.successLight : AppColors.errorLight, borderRadius: BorderRadius.circular(20)),
                    child: Text(r.$1 ? 'Funds secured' : 'Not paid', style: _t(11, w: FontWeight.w600, c: r.$1 ? AppColors.success : AppColors.error)),
                  ),
                ]),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      _Card(
        radius: 16,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.whenAChatGoesOffApp, style: _t(13, w: FontWeight.w600)),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: const BoxDecoration(color: AppColors.grayComponent, borderRadius: BorderRadius.only(topLeft: Radius.circular(14), topRight: Radius.circular(14), bottomRight: Radius.circular(14), bottomLeft: Radius.circular(4))),
              child: Text(tr.abegLetMePayDirectTo, style: _t(13, h: 1.45)),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.errorLight, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.redBorder)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const PhosphorIcon(PhosphorIconsFill.shieldWarning, size: 18, color: AppColors.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    offApp.value == 'kept'
                        ? 'Good. Keep it on Cleer: payments outside Cleer have no protection.'
                        : 'Cleer warning: paying outside Cleer means no refund and no dispute help. Most scams reported to us start this way.',
                    style: _t(12, c: AppColors.error, h: 1.45),
                  ),
                ),
              ]),
              if (offApp.value == null) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: _Tap(onTap: () => offApp.value = 'kept', radius: 10, color: AppColors.primary, child: SizedBox(height: 38, child: Center(child: Text(tr.keepItOnCleer, style: _t(12, w: FontWeight.w600, c: _navy)))))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _Tap(
                      onTap: () => const ComplaintRoute().push(context),
                      radius: 10, color: Colors.white, border: AppColors.redBorder,
                      child: SizedBox(height: 38, child: Center(child: Text(tr.report, style: _t(12, w: FontWeight.w600, c: AppColors.error)))),
                    ),
                  ),
                ]),
              ],
            ]),
          ),
          const SizedBox(height: 8),
          Text(tr.thisIsAnExampleCleerShows, style: _t(11, c: _grey, h: 1.4)),
        ]),
      ),
    ];
  }

  List<Widget> _protection() {
    // Only safeguards the backend enforces today.
    const rows = [
      (PhosphorIconsFill.identificationCard, 'Payouts only to accounts in your name', 'A bank account in another name is refused, so a thief can’t cash out to theirs.'),
      (PhosphorIconsFill.key, 'Delivery codes and proof on delivery', 'A delivery only counts with the buyer’s code or recorded proof.'),
      (PhosphorIconsFill.password, 'Your PIN before money is released', 'Releasing funds asks for your Cleer PIN once you’ve set one.'),
      (PhosphorIconsFill.lockSimple, 'Links locked to one phone number', 'A deal link sent to you opens only for your number.'),
      (PhosphorIconsFill.chatCircleText, 'Warnings about off-app payment requests', 'Chats asking you to pay, or be paid, outside Cleer are flagged.'),
    ];
    const never = ['Message you first on WhatsApp, Instagram or by phone', 'Ask for your PIN, OTP or password', 'Ask you to pay into a personal account to “unlock” funds'];
    return [
      _Card(
        radius: 16,
        child: Column(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: const BoxDecoration(color: AppColors.successLight, border: Border(bottom: BorderSide(color: AppColors.green200))),
            child: Row(children: [
              const PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 18, color: AppColors.green700),
              const SizedBox(width: 8),
              Expanded(child: Text(tr.theseAreBuiltIntoCleerAnd, style: _t(12, c: AppColors.green850, h: 1.45))),
            ]),
          ),
          for (final (i, r) in rows.indexed)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: _hair))),
              child: Row(children: [
                PhosphorIcon(r.$1, size: 20, color: _navy),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.$2, style: _t(13, w: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(r.$3, style: _t(12, c: _grey, h: 1.4)),
                  ]),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 11, color: AppColors.success),
                    const SizedBox(width: 4),
                    Text(tr.alwaysOn, style: _t(11, w: FontWeight.w600, c: AppColors.success)),
                  ]),
                ),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      _Card(
        radius: 16,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.cleerWillNever, style: _t(14, w: FontWeight.w600)),
          for (final n in never)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(top: 1), child: PhosphorIcon(PhosphorIconsFill.xCircle, size: 16, color: AppColors.error)),
                const SizedBox(width: 10),
                Expanded(child: Text(n, style: _t(13, c: AppColors.grey800, h: 1.45))),
              ]),
            ),
        ]),
      ),
    ];
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.r, required this.reported, required this.onReport});
  final _Result r;
  final bool reported;
  final VoidCallback onReport;
  @override
  Widget build(BuildContext context) {
    final (bg, bd, fg, icon) = switch (r.kind) {
      'bad' => (AppColors.errorLight, AppColors.error, AppColors.error, PhosphorIconsFill.warningOctagon),
      'fresh' => (AppColors.cFFFBF6EF, AppColors.amberBright, AppColors.amberText, PhosphorIconsFill.info),
      _ => (AppColors.successLight, AppColors.green700, AppColors.success, PhosphorIconsFill.sealCheck),
    };
    final bad = r.kind == 'bad';
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: bd, width: 2)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: bg,
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            PhosphorIcon(icon, size: 30, color: fg),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.title, style: _t(17, w: FontWeight.w600, c: fg)),
                const SizedBox(height: 2),
                Text(r.body, style: _t(13, c: AppColors.grey800, h: 1.4)),
              ]),
            ),
          ]),
        ),
        for (final row in r.rows)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: _hair))),
            child: Row(children: [
              Text(row.$1, style: _t(13, c: _grey)),
              const SizedBox(width: 12),
              Expanded(child: Text(row.$2, textAlign: TextAlign.right, style: _t(13, w: FontWeight.w600))),
            ]),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: _hair))),
          child: _Tap(
            onTap: reported ? null : onReport,
            radius: 12,
            color: reported ? AppColors.successLight : bad ? AppColors.error : Colors.white,
            border: reported || bad ? null : AppColors.redBorder,
            child: SizedBox(
              height: 46,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                PhosphorIcon(reported ? PhosphorIconsBold.check : PhosphorIconsBold.flag, size: 16, color: reported ? AppColors.success : bad ? Colors.white : AppColors.error),
                const SizedBox(width: 6),
                Text(reported ? 'Report added' : bad ? 'Add my report' : 'Scammed by them? Report', style: _t(15, w: FontWeight.w600, c: reported ? AppColors.success : bad ? Colors.white : AppColors.error)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Tap extends StatelessWidget {
  const _Tap({super.key, required this.child, required this.onTap, required this.radius, required this.color, this.border});
  final Widget child;
  final VoidCallback? onTap;
  final double radius;
  final Color color;
  final Color? border;
  @override
  Widget build(BuildContext context) => Material(
        color: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: border == null ? BorderSide.none : BorderSide(color: border!)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: child),
      );
}

class _Card extends StatelessWidget {
  const _Card({super.key, required this.child, this.radius = 18, this.padding = EdgeInsets.zero});
  final Widget child;
  final double radius;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(radius), border: Border.all(color: _line)),
        child: child,
      );
}

/// "Scams this week" on the free checker: counts of what people reported in the last 7 days (server scamWeek).
class ScamWeek {
  const ScamWeek({required this.reports, required this.accounts, required this.phones, required this.shops, required this.repeated, this.from, this.to});
  final int reports, accounts, phones, shops, repeated;
  final DateTime? from, to;
  factory ScamWeek.fromJson(Map j) {
    final t = (j['byType'] as Map?) ?? const {};
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    return ScamWeek(reports: n(j['reports']), accounts: n(t['ACCOUNT']), phones: n(t['PHONE']), shops: n(t['HANDLE']), repeated: n(j['repeated']),
        from: DateTime.tryParse('${j['from']}'), to: DateTime.tryParse('${j['to']}'));
  }
}

final scamWeekProvider = FutureProvider.autoDispose<ScamWeek?>((ref) async {
  final r = await runPublic(ref.watch(growthRepositoryProvider), 'scamWeek', const {});
  return r is Map ? ScamWeek.fromJson(r) : null;
});

class ScamWeekCard extends StatelessWidget {
  const ScamWeekCard({super.key, required this.week});
  final ScamWeek week;
  @override
  Widget build(BuildContext context) {
    final f = DateFormat('d MMM');
    final rows = [
      if (week.accounts > 0) (PhosphorIconsFill.bank, tr.ckxWeekAccounts(week.accounts)),
      if (week.phones > 0) (PhosphorIconsFill.phone, tr.ckxWeekPhones(week.phones)),
      if (week.shops > 0) (PhosphorIconsFill.storefront, tr.ckxWeekShops(week.shops)),
      if (week.repeated > 0) (PhosphorIconsFill.warningOctagon, tr.ckxWeekRepeated(week.repeated)),
    ];
    return _Card(
      key: const Key('scam-week'),
      radius: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            const PhosphorIcon(PhosphorIconsFill.siren, size: 20, color: AppColors.error),
            const SizedBox(width: 8),
            Expanded(child: Text(tr.ckxScamsThisWeek, style: _t(14, w: FontWeight.w600))),
            if (week.from != null && week.to != null) Text('${f.format(week.from!.toLocal())}–${f.format(week.to!.toLocal())}', style: _t(12, c: _grey)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: _hair))),
          child: Text(tr.ckxWeekReports(week.reports), style: _t(14, w: FontWeight.w600)),
        ),
        for (final (icon, text) in rows)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: _hair))),
            child: Row(children: [PhosphorIcon(icon, size: 16, color: _navy), const SizedBox(width: 10), Expanded(child: Text(text, style: _t(13, c: AppColors.grey800, h: 1.4)))]),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: _hair))),
          child: Text(tr.ckxWeekNote, style: _t(12, c: _grey, h: 1.4)),
        ),
      ]),
    );
  }
}
