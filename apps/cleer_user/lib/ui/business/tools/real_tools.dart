// Business tools for signed-in sellers. Same look as the prototype screens, but every figure is the seller's own
// data. Tools Cleer can't run yet are not shown to signed-in sellers at all.
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer/ui/bring/bring_screens.dart' show BringTellScreen;
import 'package:cleer/ui/business/tools/biz_mode.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer/ui/business/tools/staff_tools.dart' show LoadFailedNote, nigerianNational;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider, storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart' show NotFound;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/widgets/on_mint.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

/// Autopilot rules the backend runs today: (read action, write action, title, description).
List<(String, String, String, String)> realRules() => [
      ('paymentLinkReminderSettings', 'setPaymentLinkReminders', tr.businessReminderToggle, tr.businessReminderHelp),
      ('bookingReminderSettings', 'setBookingReminders', tr.businessBookingReminderToggle, tr.businessBookingReminderHelp),
      ('completionFollowupSettings', 'setCompletionFollowups', tr.businessCompletionFollowup, tr.businessCompletionFollowupHelp),
    ];

final realRuleProvider = FutureProvider.autoDispose.family<bool, String>((ref, readAction) async {
  final userId = ref.watch(userProfileProvider.select((p) => p.value?.id));
  if (userId == null) return false;
  final r = await runGrowth(ref.watch(growthRepositoryProvider), readAction);
  return r is Map && r['enabled'] == true;
});

String realAutoHeadline(BizMode m) => switch (m) {
      BizMode.products => tr.bizAutoHeadProducts,
      BizMode.services => tr.bizAutoHeadServices,
      BizMode.contractors => tr.bizAutoHeadContractors,
      BizMode.freelance => tr.bizAutoHeadFreelance,
    };

/// How a deal runs on Cleer for each business type: (icon, step, note, done by the seller).
List<(IconData, String, String, bool)> realSteps(BizMode mode) => switch (mode) {
      BizMode.products => [
          (PhosphorIconsBold.lockKey, tr.bizStepP1, tr.bizStepP1n, false),
          (PhosphorIconsBold.package, tr.bizStepP2, tr.bizStepP2n, false),
          (PhosphorIconsBold.handArrowUp, tr.bizStepP3, tr.bizStepP3n, true),
          (PhosphorIconsBold.mapPin, tr.bizStepP4, tr.bizStepP4n, false),
          (PhosphorIconsBold.sealCheck, tr.bizStepP5, 'After confirmed delivery and the inspection deadline. If proof is missing or there’s a dispute, Cleer checks first.', false),
          (PhosphorIconsBold.receipt, tr.bizStepP6, tr.bizStepP6n, false),
        ],
      BizMode.services => [
          (PhosphorIconsBold.lockKey, tr.bizStepS1, tr.bizStepS1n, false),
          (PhosphorIconsBold.bell, tr.bizStepS2, tr.bizStepS2n, false),
          (PhosphorIconsBold.sparkle, tr.bizStepS3, tr.bizStepS3n, true),
          (PhosphorIconsBold.sealCheck, tr.bizStepS4, 'Cleer reviews a no-show claim before any money moves.', false),
          (PhosphorIconsBold.chatCircleText, tr.bizStepS5, tr.bizStepS5n, false),
        ],
      BizMode.contractors => [
          (PhosphorIconsBold.filePlus, tr.bizStepC1, tr.bizStepC1n, true),
          (PhosphorIconsBold.lockKey, tr.bizStepC2, tr.bizStepC2n, false),
          (PhosphorIconsBold.hammer, tr.bizStepC3, tr.bizStepC3n, true),
          (PhosphorIconsBold.sealCheck, tr.bizStepC4, tr.bizStepC4n, false),
          (PhosphorIconsBold.receipt, tr.bizStepC5, tr.bizStepC5n, false),
        ],
      BizMode.freelance => [
          (PhosphorIconsBold.filePlus, tr.bizStepF1, tr.bizStepF1n, true),
          (PhosphorIconsBold.lockKey, tr.bizStepF2, tr.bizStepF2n, false),
          (PhosphorIconsBold.paintBrush, tr.bizStepF3, tr.bizStepF3n, true),
          (PhosphorIconsBold.sealCheck, tr.bizStepF4, tr.bizStepF4n, false),
          (PhosphorIconsBold.repeat, tr.bizStepF5, tr.bizStepF5n, false),
        ],
    };

class RealAutopilotScreen extends HookConsumerWidget {
  const RealAutopilotScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(bizModeProvider);
    final steps = realSteps(mode);
    final saving = useState<String?>(null);
    final rules = realRules();
    final settings = [for (final rule in rules) ref.watch(realRuleProvider(rule.$1))];
    final on = settings.where((setting) => setting.value == true).length;
    final settingsKnown = settings.every((setting) => setting.hasValue && !setting.hasError);
    final yours = steps.where((s) => s.$4).length;
    return PScreen(
      title: 'Autopilot',
      tag: on > 0 ? 'On' : settingsKnown ? 'Off' : 'Checking',
      tagGreen: on > 0,
      children: [
        // Biz-Autopilot: what autopilot is, in one line, before the figures.
        Text(tr.bizAutoIntro, key: const Key('auto-intro'), style: pt(13, c: PC.slate, h: 1.45)),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: HeroCard.decoration(radius: 20),
          child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.bizAutoCleerDid, style: pt(12, c: PC.navySub)),
                  const SizedBox(height: 2),
                  Text('${steps.length - yours} steps', style: pt(26, w: w6, c: AppColors.onHero)),
                ]),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.bizAutoYouDid, style: pt(12, c: PC.navySub)),
                  const SizedBox(height: 2),
                  Text('$yours ${yours == 1 ? 'step' : 'steps'}', style: pt(26, w: w6, c: AppColors.onHero)),
                ]),
              ),
            ]),
            const SizedBox(height: 10),
            Text(realAutoHeadline(mode), style: pt(13, c: PC.navyText, h: 1.45)),
          ])),
        ),
        Column(children: [
          for (final (i, s) in steps.indexed)
            PStep(
              last: i == steps.length - 1,
              minLine: 12,
              marker: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: s.$4 ? PC.peach : PC.greenBg, shape: BoxShape.circle),
                child: Center(child: PhosphorIcon(s.$1, size: 15, color: s.$4 ? PC.amber : PC.green)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(s.$2, style: pt(14, w: w6, h: 1.3))),
                  const SizedBox(width: 8),
                  Text(s.$4 ? 'YOU' : 'CLEER', style: pt(11, w: w7, ls: .04, c: s.$4 ? PC.amber : PC.green)),
                ]),
                const SizedBox(height: 3),
                Text(s.$3, style: pt(12, c: PC.slate, h: 1.4)),
                const SizedBox(height: 6),
              ]),
            ),
        ]),
        Text(tr.bizAutoRules, style: pt(15, w: w6, c: PC.navy)),
        PList(rows: [
          for (final r in rules)
            Builder(builder: (_) {
              final value = ref.watch(realRuleProvider(r.$1));
              return InkWell(
                onTap: value.hasError && saving.value == null
                    ? () => ref.invalidate(realRuleProvider(r.$1))
                    : value.hasValue && !value.isLoading && saving.value == null
                    ? () async {
                        saving.value = r.$1;
                        try {
                          await runGrowth(ref.read(growthRepositoryProvider), r.$2, {'enabled': !(value.value ?? false)});
                          if (context.mounted) ref.invalidate(realRuleProvider(r.$1));
                        } catch (e) {
                          if (context.mounted) say(context, failureText(e));
                        } finally {
                          if (context.mounted) saving.value = null;
                        }
                      }
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.$3, style: pt(14)),
                        const SizedBox(height: 2),
                        Text(value.hasError ? tr.businessReminderUnavailable : r.$4, style: pt(12, c: PC.mute)),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    if (value.hasError)
                      Text(tr.businessRetry)
                    else if (saving.value == r.$1 || value.isLoading)
                      const PSpin()
                    else
                      PToggle(value.value ?? false),
                  ]),
                ),
              );
            }),
        ]),
        const _ShopRules(),
        Text(tr.bizAutoNever, key: const Key('auto-never'), style: pt(12, c: PC.mute, h: 1.45)),
      ],
    );
  }
}

/// Autopilot rules for a shop (Biz-Autopilot): orders at the listed price are always accepted, sold-out items can be
/// hidden, and booking a courier on payment is not built yet. Shown only to a seller with a shop.
class _ShopRules extends HookConsumerWidget {
  const _ShopRules();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(myStorefrontProvider).value;
    final saving = useState(false);
    if (store == null) return const SizedBox.shrink();
    Future<void> toggle() async {
      saving.value = true;
      try {
        final r = await ref.read(storefrontRepositoryProvider).action('update', {'hideSoldOut': !store.hideSoldOut});
        r.getOrThrow();
        if (context.mounted) ref.invalidate(myStorefrontProvider);
      } catch (e) {
        if (context.mounted) say(context, failureText(e));
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    Widget row(String title, String sub, Widget trailing, {Key? key, VoidCallback? onTap}) => InkWell(
          key: key,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: pt(14)),
                  const SizedBox(height: 2),
                  Text(sub, style: pt(12, c: PC.mute)),
                ]),
              ),
              const SizedBox(width: 12),
              trailing,
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.sellAutoShopRules, style: pt(15, w: w6, c: PC.navy)),
      const SizedBox(height: 8),
      PList(rows: [
        row(tr.sellAutoAccept, tr.sellAutoAcceptSub, Text(tr.sellAutoAlwaysOn, style: pt(12, w: w6, c: PC.green)), key: const Key('auto-accept')),
        row(tr.sellAutoCourier, tr.sellAutoCourierSub, Text(tr.sellNotYet, style: pt(12, w: w6, c: PC.amber)), key: const Key('auto-courier')),
        row(tr.sellAutoSoldOut, tr.sellAutoSoldOutSub, saving.value ? const PSpin() : PToggle(store.hideSoldOut), key: const Key('auto-sold-out'), onTap: saving.value ? null : toggle),
      ]),
    ]);
  }
}

class RealTodayScreen extends ConsumerWidget {
  const RealTodayScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProfileProvider);
    final ongoing = ref.watch(userOngoingAgreementsProvider);
    final me = user.value;
    final needs = ref.watch(needsActionAgreementsProvider).where((a) => a.id != null && a.isReceivedBy(me)).toList();
    final needsIds = needs.map((agreement) => agreement.id).toSet();
    final waiting = (ongoing.value ?? const []).where((a) => a.id != null && a.isReceivedBy(me) && !needsIds.contains(a.id)).toList();
    final now = DateTime.now();
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final held = waiting.fold<double>(0, (t, a) => t + a.amount);
    return PScreen(
      title: 'Today',
      trailing: '${days[now.weekday - 1]} ${now.day} ${months[now.month - 1]}',
      children: [
        PHero(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16), gap: 6, children: [
          Text(tr.yourSalesRightNow, style: pt(13, c: PC.navySub)),
          Text(
            ongoing.isLoading && !ongoing.hasValue
                ? '…'
                : '${needs.length + waiting.length} open ${needs.length + waiting.length == 1 ? 'deal' : 'deals'} · ${naira(held + needs.fold<double>(0, (t, a) => t + a.amount))}',
            style: pt(22, w: w6, c: AppColors.onHero, h: 1.25),
          ),
        ]),
        Text(tr.needsYou('${needs.isEmpty ? 'all clear' : '${needs.length} left'}'), style: pt(15, w: w6, c: PC.navy)),
        if (ongoing.hasError || user.hasError) ...[
          PNote(tone: PTone.red, body: tr.businessTasksUnavailable),
          TextButton(
            onPressed: () {
              if (user.hasError) ref.invalidate(userProfileProvider);
              ref.invalidate(userOngoingAgreementsProvider);
            },
            child: Text(tr.businessRetry),
          ),
        ] else if (needs.isEmpty && !ongoing.isLoading && !user.isLoading)
          const PNote(icon: PhosphorIconsFill.checkCircle, body: 'Nothing needs you right now.'),
        for (final a in needs)
          PBox(
            border: PC.amberLine,
            onTap: () => AgreementDetailsRoute(id: a.id!).push(context),
            child: Row(children: [
              const PhosphorIcon(PhosphorIconsFill.clockCountdown, size: 22, color: PC.amber),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.description.isEmpty ? a.shortCode : a.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(14, w: w6, h: 1.3)),
                  const SizedBox(height: 2),
                  Text('${naira(a.amount)} · ${a.shortCode}', style: pt(12, c: PC.slate)),
                ]),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: PC.mint, borderRadius: BorderRadius.circular(10)),
                child: Text(tr.open, style: pt(13, w: w6, c: PC.navy)),
              ),
            ]),
          ),
        if (waiting.isNotEmpty) ...[
          Text(tr.otherOpenSales, style: pt(15, w: w6, c: PC.navy)),
          PList(rows: [
            for (final a in waiting.take(8))
              InkWell(
                onTap: () => AgreementDetailsRoute(id: a.id!).push(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(children: [
                    const PhosphorIcon(PhosphorIconsFill.hourglassMedium, size: 18, color: PC.brand),
                    const SizedBox(width: 10),
                    Expanded(child: Text(a.description.isEmpty ? a.shortCode : a.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(13, h: 1.35))),
                    const SizedBox(width: 10),
                    Text(naira(a.amount), style: pt(12, c: PC.mute)),
                  ]),
                ),
              ),
          ]),
        ],
      ],
    );
  }
}

final _customersProvider = FutureProvider.autoDispose<(Map<String, dynamic>?, Map<String, dynamic>?)>((ref) async {
  final repo = ref.watch(storefrontRepositoryProvider);
  final c = await repo.action('storefrontCustomers');
  // Only "no shop yet" is an empty state. Any other failure is shown as one, with a way to try again.
  final customers = c.fold<Map<String, dynamic>?>((m) => m, (e) => e is NotFound || failureCode(e) == 'NOT_FOUND' ? null : throw e);
  if (customers == null) return (null, null);
  final f = await repo.action('storefrontSalesFunnel');
  return (customers, f.fold((m) => m, (_) => null));
});

typedef WarmLead = ({String id, String firstName, String listingTitle, String reason, DateTime? at});

final warmLeadsProvider = FutureProvider.autoDispose<List<WarmLead>>((ref) async {
  final r = await ref.watch(storefrontRepositoryProvider).action('warmLeads');
  final data = r.getOrThrow();
  return [
    for (final l in (data['leads'] as List? ?? const []))
      (id: '${l['id']}', firstName: '${l['firstName']}', listingTitle: '${l['listingTitle']}', reason: '${l['reason']}', at: DateTime.tryParse('${l['at']}')),
  ];
});

String _leadReason(String r) => switch (r) {
      'CHECKOUT' => 'Started checkout, didn’t pay',
      'QUESTION' => 'Asked a question',
      _ => 'Wants it back in stock',
    };

String _leadAgo(DateTime? t) {
  if (t == null) return '';
  final h = DateTime.now().difference(t.toLocal()).inHours;
  return h < 1 ? 'just now' : h < 24 ? '${h}h ago' : '${h ~/ 24}d ago';
}

/// Warm leads with a once-a-week reminder each. Names are first names only; Cleer sends the reminder.
class WarmLeadsCard extends HookConsumerWidget {
  const WarmLeadsCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leads = ref.watch(warmLeadsProvider);
    final sent = useState<Set<String>>({});
    final pending = useState<Set<String>>({});
    Future<void> remind(WarmLead l) async {
      if (pending.value.contains(l.id) || sent.value.contains(l.id)) return;
      pending.value = {...pending.value, l.id};
      try {
        final r = await ref.read(storefrontRepositoryProvider).action('nudgeLead', {'id': l.id});
        r.getOrThrow();
        if (!context.mounted) return;
        sent.value = {...sent.value, l.id};
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.reminderSentTo5e638('${l.firstName}'))));
      } catch (e) {
        if (context.mounted) say(context, failureText(e));
      } finally {
        if (context.mounted) pending.value = {...pending.value}..remove(l.id);
      }
    }

    final rows = leads.value ?? const <WarmLead>[];
    return PBox(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.warmLeadsLast14Days, style: pt(13, w: w6, c: PC.navy)),
        const SizedBox(height: 4),
        Text(tr.peopleWhoStartedBuyingAskedAbout, style: pt(12, c: PC.slate, h: 1.4)),
        const SizedBox(height: 10),
        if (leads.isLoading && !leads.hasValue) const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (leads.hasError)
          TextButton(
            onPressed: () => ref.invalidate(warmLeadsProvider),
            child: Text(tr.businessRetry),
          )
        else if (leads.hasValue && rows.isEmpty)
          Text(tr.noWarmLeadsRightNow, style: pt(13, c: PC.mute)),
        for (final l in rows)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${l.firstName} · ${l.listingTitle}', maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(13, w: w6, c: PC.navy)),
                  Text('${_leadReason(l.reason)} · ${_leadAgo(l.at)}', style: pt(11, c: PC.slate)),
                ]),
              ),
              const SizedBox(width: 8),
              PBtn(sent.value.contains(l.id) ? 'Sent' : pending.value.contains(l.id) ? 'Sending…' : 'Remind', expand: false, height: 36, size: 13,
                  kind: sent.value.contains(l.id) || pending.value.contains(l.id) ? PBtnKind.greyMuted : PBtnKind.mint,
                  onTap: sent.value.contains(l.id) || pending.value.contains(l.id) ? null : () => remind(l)),
            ]),
          ),
      ]),
    );
  }
}

class RealCustomersScreen extends ConsumerWidget {
  const RealCustomersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_customersProvider);
    final c = data.value?.$1, f = data.value?.$2;
    String n(Object? v) => v is num ? '${v.toInt()}' : '—';
    Widget stat(String v, String k) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v, style: pt(22, w: w6, c: PC.navy)),
            const SizedBox(height: 2),
            Text(k, style: pt(12, c: PC.slate)),
          ]),
        );
    return PScreen(title: 'Customers', children: [
      if (data.isLoading && !data.hasValue) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep))),
      if (data.hasError && !data.isLoading) LoadFailedNote(error: data.error!, onRetry: () => ref.invalidate(_customersProvider)),
      if (data.hasValue && !data.hasError && c == null) const PNote(tone: PTone.grey, body: 'Customers appear here once you have a storefront and completed shop orders.'),
      if (c != null) ...[
        PBox(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.shopBuyersLast12Months, style: pt(13, w: w6, c: PC.navy)),
            const SizedBox(height: 12),
            Row(children: [stat(n(c['buyers']), 'Buyers'), stat(n(c['repeatBuyers']), 'Came back'), stat(n(c['quietBuyers']), 'Quiet 90+ days')]),
          ]),
        ),
        if (f != null)
          PBox(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.shopCheckoutsLast30Days, style: pt(13, w: w6, c: PC.navy)),
              const SizedBox(height: 12),
              Row(children: [stat(n(f['checkouts']), 'Started'), stat(n(f['funded']), 'Paid'), stat(n(f['awaitingPayment']), 'Not paid yet')]),
            ]),
          ),
        for (final (key, title, rows) in [('customers-repeat', tr.sellCustRepeat, c['repeat']), ('customers-quiet', tr.sellCustQuiet, c['quiet'])])
          if (rows is List && rows.isNotEmpty)
            PBox(
              key: Key(key),
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: pt(13, w: w6, c: PC.navy)),
                for (final r in rows.whereType<Map>())
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${r['name']}', style: pt(13, w: w6, c: PC.navy)),
                          Text(
                            key == 'customers-repeat'
                                ? tr.sellCustOrdersLast((r['orders'] as num?)?.toInt() ?? 0, _shortDate(r['lastAt']))
                                : tr.sellCustLastOrder(_shortDate(r['lastAt'])),
                            style: pt(11, c: PC.slate),
                          ),
                        ]),
                      ),
                      Text(naira((r['spent'] as num?) ?? 0), style: pt(13, w: w6, c: PC.navy)),
                    ]),
                  ),
              ]),
            ),
        const WarmLeadsCard(),
        Row(children: [PBtn(tr.sellCustBringBack, key: const Key('customers-bring'), onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BringTellScreen())))]),
      ],
      Text(tr.builtFromYourCleerDealsSellers, style: pt(12, c: PC.mute, h: 1.45)),
    ]);
  }
}

String _shortDate(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}');
  return d == null ? '' : DateFormat('d MMM').format(d.toLocal());
}

String _monthYear(String date) {
  final d = DateTime.tryParse(date);
  return d == null ? date : DateFormat('MMMM yyyy').format(d);
}

class RealCheckBuyerScreen extends HookConsumerWidget {
  const RealCheckBuyerScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = useTextEditingController();
    final busy = useState(false);
    final result = useState<Map<String, dynamic>?>(null);
    final error = useState<String?>(null);
    useListenable(phone);
    final digits = phone.text.replaceAll(RegExp(r'\D'), '');
    final national = nigerianNational(phone.text);
    final validPhone = national != null;
    Future<void> check() async {
      if (busy.value || !validPhone) return;
      final requested = phone.text;
      busy.value = true;
      error.value = null;
      result.value = null;
      try {
        final r = await runGrowth(ref.read(growthRepositoryProvider), 'lookupRecipient', {'phone': '0$national'});
        if (context.mounted && phone.text == requested) {
          result.value = r is Map ? Map<String, dynamic>.from(r) : {'found': false};
        }
      } catch (e) {
        if (context.mounted && phone.text == requested) error.value = failureText(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final r = result.value;
    final found = r?['found'] == true;
    final lost = (r?['lostDisputes'] as num?)?.toInt() ?? 0;
    final deals = (r?['completedCount'] as num?)?.toInt() ?? 0;
    return PScreen(
      title: 'Check a buyer',
      children: [
        Text(tr.beforeYouShipSeeThisPhone, style: pt(14, c: PC.slate, h: 1.5)),
        TextField(
          controller: phone,
          keyboardType: TextInputType.phone,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')), LengthLimitingTextInputFormatter(18)],
          decoration: InputDecoration(labelText: 'Buyer’s phone number', hintText: '0803 000 0000', errorText: !validPhone && digits.length >= 11 ? tr.phoneNumberNotValid : null),
          onChanged: (_) {
            result.value = null;
            error.value = null;
          },
          onSubmitted: (_) => check(),
        ),
        if (error.value != null) PNote(tone: PTone.red, body: error.value),
        if (r != null && !found)
          const PNote(tone: PTone.grey, icon: PhosphorIconsFill.userCircleDashed, title: 'No public Cleer profile found', body: 'Wait until the agreement shows Funds held before you ship. Screenshots and bank alerts can be faked.'),
        if (found) ...[
          PBox(
            child: Row(children: [
              PAvatar(('${r!['name'] ?? '?'}').trim().isEmpty ? '?' : '${r['name']}'.trim()[0].toUpperCase()),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${r['name'] ?? ''}', style: pt(14, w: w6)),
                  if (r['memberSince'] != null) Text(tr.onCleerSince('${_monthYear('${r['memberSince']}')}'), style: pt(13, c: PC.slate)),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: r['verified'] == true ? PC.greenBg : PC.chip, borderRadius: BorderRadius.circular(20)),
                child: Text(r['verified'] == true ? 'ID verified' : 'ID not verified', style: pt(12, w: w6, c: r['verified'] == true ? PC.green : PC.slate)),
              ),
            ]),
          ),
          if (lost > 0)
            PNote(tone: PTone.red, border: true, icon: PhosphorIconsFill.warning, title: 'Disputes lost: $lost', body: 'Ship with a packing photo and tracking, and only after the deal shows Funds held.')
          else if (deals == 0)
            const PNote(tone: PTone.blue, icon: PhosphorIconsFill.info, title: 'New to Cleer', body: 'No completed deals yet. That is normal for a first-time buyer. Wait for Funds held before you ship.')
          else
            PNote(icon: PhosphorIconsFill.checkCircle, title: 'No disputes lost', body: '$deals completed Cleer ${deals == 1 ? 'deal' : 'deals'}. Still wait for Funds held before you hand anything over.'),
        ],
        Text(tr.lookupsAreLimitedEachHourTo, style: pt(12, c: PC.mute, h: 1.45)),
      ],
      footer: [PBtn('Check', icon: PhosphorIconsBold.magnifyingGlass, kind: PBtnKind.mint, spin: busy.value, onTap: validPhone && !busy.value ? check : null)],
    );
  }
}
