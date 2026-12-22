import 'package:cleer/domain/policies/first_deal.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy2.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/home/reminders/reminders_screen.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/ui/storefront/find/find_widgets.dart' show shopInitials;
import 'package:cleer/ui/storefront/reorder/reorder_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Back-1-Home: what Home adds for someone who has used Cleer before. Three sections under the summary card, each
/// shown only when it has something to say: how far the next level is, shop orders they can order again, and what is
/// coming up on their open deals.

/// The shop orders this person can order again today, newest first (growth action buyAgain, shared/reorder.ts). The
/// app names its newest finished deals where the person was the buyer; the server keeps the ones that came from a
/// shop listing that can still be bought.
final buyAgainProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  if (ref.watch(guestModeProvider)) return SampleBuy2.buyAgain();
  final me = await ref.watch(userProfileProvider.selectAsync((u) => u?.id));
  if (me == null) return const [];
  final finished = await ref.watch(userCompletedAgreementsProvider.future);
  final ids = buyAgainCandidates(finished.items, me);
  if (ids.isEmpty) return const [];
  final r = await runGrowth(ref.read(growthRepositoryProvider), 'buyAgain', {'agreementIds': ids});
  return [
    for (final item in (r is Map ? r['items'] : null) as List? ?? const [])
      if (item is Map && item['agreementId'] is String) Map<String, dynamic>.from(item),
  ];
});

/// The deals worth asking the server about: released, bought by [me], newest first, no more than the rule allows.
List<String> buyAgainCandidates(List<Agreement> finished, String me) {
  final mine = [
    for (final a in finished)
      if (a.id != null && a.status == AgreementStatus.released && (a.senderId ?? a.sender?.id) == me) a,
  ]..sort((x, y) => (y.createdAt ?? DateTime(1970)).compareTo(x.createdAt ?? DateTime(1970)));
  return [for (final a in mine.take(CleerRules.buyAgainCandidates)) a.id!];
}

/// One person on Home's "Pay again": the deal to repeat, and the name and initials the server gave.
typedef PayAgainPerson = ({String agreementId, String name, String initials});

/// Home "Pay again" (CEO, 22 Dec 2026): people this buyer paid in a deal that finished cleanly, newest first (growth
/// action payAgain, shared/pay-again.ts). The app names its newest deals it bought; the server keeps the ones that
/// were released with no dispute and no block either way, one per seller. Names and initials only, never a number.
final payAgainProvider = FutureProvider.autoDispose<List<PayAgainPerson>>((ref) async {
  if (ref.watch(guestModeProvider)) return const [];
  final me = await ref.watch(userProfileProvider.selectAsync((u) => u?.id));
  if (me == null) return const [];
  final finished = await ref.watch(userCompletedAgreementsProvider.future);
  final ids = buyAgainCandidates(finished.items, me);
  if (ids.isEmpty) return const [];
  final r = await runGrowth(ref.read(growthRepositoryProvider), 'payAgain', {'agreementIds': ids});
  return payAgainPeople(r);
});

/// The people in the server's answer, at most CleerRules.payAgainShown; anything malformed is left out.
List<PayAgainPerson> payAgainPeople(Object? answer) {
  final people = answer is Map ? answer['people'] : null;
  return [
    for (final p in people is List ? people : const [])
      if (p is Map && p['agreementId'] is String && p['name'] is String && '${p['name']}'.trim().isNotEmpty)
        (agreementId: p['agreementId'] as String, name: '${p['name']}'.trim(), initials: '${p['initials'] ?? ''}'.trim()),
  ].take(CleerRules.payAgainShown).toList();
}

/// "3 weeks ago" for when something was last ordered.
String agoText(DateTime then, DateTime now) {
  final p = agoParts(then, now);
  if (p.days < 7) return tr.backDaysAgo(p.days);
  if (p.days < 60) return tr.backWeeksAgo(p.weeks);
  return tr.backMonthsAgo(p.months);
}

/// A section's title with its link on the right.
class _Head extends StatelessWidget {
  const _Head({required this.title, required this.action, required this.onAction, required this.actionKey});
  final String title, action;
  final VoidCallback onAction;
  final Key actionKey;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(title, style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000))),
            GestureDetector(
              key: actionKey,
              onTap: onAction,
              child: Text(action, style: context.typo.bodySmall.copyWith(fontSize: 12, fontWeight: FontWeight.w500, height: 1.3, color: AppColors.brandDeep)),
            ),
          ],
        ),
      );
}

/// How far the next level is, with its perks as the Levels page lists them. Nothing before the first finished deal
/// (there is no level yet) and nothing at the top level.
class HomeLevelProgress extends StatelessWidget {
  const HomeLevelProgress({super.key, required this.current, required this.completed});
  final CleerLevel? current;
  final int completed;

  @override
  Widget build(BuildContext context) {
    final specs = levelSpecs;
    final i = specs.indexWhere((l) => l.level == current);
    if (i < 0 || i + 1 >= specs.length) return const SizedBox.shrink();
    final next = specs[i + 1];
    final left = next.threshold - completed;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KitCard(
        key: const Key('home-level-progress'),
        borderColor: AppColors.border,
        onTap: () => LevelsRoute().push<void>(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const PhosphorIcon(PhosphorIconsFill.medal, size: 18, color: AppColors.goldText),
                const Gap(8),
                Expanded(
                  // With the deals done but the level's other condition unmet, the condition is what is left to do.
                  child: Text(left > 0 ? tr.backLevelMore(left, next.name) : next.requirement,
                      style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                ),
                Text(tr.backSeePerks, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.brandDeep)),
              ],
            ),
            const Gap(8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: (completed / next.threshold).clamp(0.0, 1.0), minHeight: 8, color: AppColors.goldText, backgroundColor: AppColors.surfaceSoft),
            ),
            const Gap(8),
            Text(tr.backLevelPerks(next.name, next.perks.take(2).join(' · ')), style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.35, fontWeight: FontWeight.w400, color: AppColors.grey600)),
          ],
        ),
      ),
    );
  }
}

/// Under "What do you want to do?": up to three people to pay again and "New". Tapping a person opens a new deal with
/// them filled in; the buyer types the item and amount. Nothing when there is nobody.
class HomePayAgain extends ConsumerWidget {
  const HomePayAgain({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = ref.watch(payAgainProvider).value ?? const <PayAgainPerson>[];
    if (people.isEmpty) return const SizedBox.shrink();
    const tints = [(AppColors.primaryBlueLight, AppColors.brandDeep), (AppColors.green200, AppColors.green1000), (AppColors.brandTint, AppColors.brandDeep)];
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        key: const Key('home-pay-again'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Head(
            title: tr.payAgainTitle,
            action: tr.seeAll,
            actionKey: const Key('home-pay-again-all'),
            // Finished deals are the second tab of Deals.
            onAction: () {
              ref.read(agreementsViewModelProvider.notifier).setTabIndex(1);
              AgreementsRoute().go(context);
            },
          ),
          const Gap(12),
          KitCard(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 14),
            borderColor: AppColors.border,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, p) in people.indexed)
                  Expanded(
                    child: _PayAgainCircle(
                      key: Key('home-pay-again-${p.agreementId}'),
                      label: p.name,
                      semantics: tr.payAgainPerson(p.name),
                      background: tints[i % tints.length].$1,
                      child: Text(p.initials.isEmpty ? p.name.substring(0, 1).toUpperCase() : p.initials,
                          style: context.typo.labelMedium.copyWith(fontSize: 16, fontWeight: FontWeight.w600, color: tints[i % tints.length].$2)),
                      onTap: () => CreateAgreementRoute(type: .send, again: p.agreementId, againName: p.name, againIni: p.initials).push<void>(context),
                    ),
                  ),
                for (var i = people.length; i < CleerRules.payAgainShown; i++) const Expanded(child: SizedBox.shrink()),
                Expanded(
                  child: _PayAgainCircle(
                    key: const Key('home-pay-again-new'),
                    label: tr.payAgainNew,
                    semantics: tr.payAgainNew,
                    border: AppColors.grey500,
                    child: const PhosphorIcon(PhosphorIconsBold.plus, size: 20, color: AppColors.brandDeep),
                    onTap: () => CreateAgreementRoute(type: .send).push<void>(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PayAgainCircle extends StatelessWidget {
  const _PayAgainCircle({super.key, required this.label, required this.semantics, required this.child, required this.onTap, this.background, this.border});
  final String label, semantics;
  final Widget child;
  final VoidCallback onTap;
  final Color? background, border;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: semantics,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: background,
                    shape: BoxShape.circle,
                    border: border == null ? null : Border.all(color: border!, width: 1.5),
                  ),
                  child: child,
                ),
                const Gap(8),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: context.typo.labelSmall.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              ],
            ),
          ),
        ),
      );
}

/// Shop orders to order again: one card each, with today's price. Nothing when there are none.
class HomeBuyAgain extends ConsumerWidget {
  const HomeBuyAgain({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(buyAgainProvider).value ?? const <Map<String, dynamic>>[];
    if (items.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    const tints = [AppColors.green100, AppColors.errorLight, AppColors.primaryBlueLight];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        key: const Key('home-buy-again'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Head(
            title: tr.backBuyAgain,
            action: tr.seeAll,
            actionKey: const Key('home-buy-again-all'),
            // Finished deals are the second tab of Deals.
            onAction: () {
              ref.read(agreementsViewModelProvider.notifier).setTabIndex(1);
              AgreementsRoute().go(context);
            },
          ),
          const Gap(12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, item) in items.indexed) ...[
                    if (i > 0) const Gap(10),
                    _AgainCard(item: item, tint: tints[i % tints.length], now: now),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AgainCard extends StatelessWidget {
  const _AgainCard({required this.item, required this.tint, required this.now});
  final Map<String, dynamic> item;
  final Color tint;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final id = item['agreementId'] as String;
    final store = '${item['storeName'] ?? ''}';
    final title = '${item['title'] ?? ''}';
    final price = item['price'] as num?;
    final last = DateTime.tryParse('${item['lastAt'] ?? ''}');
    // A service is something people repeat on a rhythm, so it says when they last had it.
    final sub = item['category'] == 'service_work' && last != null ? tr.backItemAgo(title, agoText(last, now)) : title;
    return SizedBox(
      width: 150,
      child: KitCard(
        key: Key('home-again-$id'),
        padding: const EdgeInsets.all(12),
        borderColor: AppColors.border,
        onTap: () => ReorderScreen.open(context, id),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
              child: Center(child: Text(shopInitials(store), style: context.typo.labelSmall.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.secondary))),
            ),
            const Gap(6),
            Text(store, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            const Gap(6),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.35, fontWeight: FontWeight.w400, color: AppColors.grey600)),
            const Gap(6),
            const Spacer(),
            Container(
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(10)),
              child: Text(price == null ? tr.backBuyAgain : tr.backAgainPrice(naira(price)),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelSmall.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.secondary)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The next dated things on this person's open deals, soonest first, in the phone's own time. The preview adds one
/// dated suggestion; real accounts have none yet. Nothing when nothing is coming up.
class HomeComingUp extends ConsumerWidget {
  const HomeComingUp({super.key});

  /// How many rows Home shows; the rest are on Reminders.
  static const rows = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final now = DateTime.now();
    final me = ref.watch(userProfileProvider).value?.id;
    final reminders = dealReminders(ref.watch(userOngoingAgreementsProvider).value ?? const [], me, now);
    final suggestion = guest ? SampleBuy2.suggestions().firstOrNull : null;
    final shown = reminders.take(suggestion == null ? rows : rows - 1).toList();
    if (shown.isEmpty && suggestion == null) return const SizedBox.shrink();

    Widget row({required Key key, required IconData icon, required bool warn, required String title, required String sub, required VoidCallback onTap}) => InkWell(
          key: key,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                KitIconBox(icon, bg: warn ? AppColors.amberTint : AppColors.brandTint, fg: warn ? AppColors.amberStrong : AppColors.brandDeep),
                const Gap(12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                      Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.35, fontWeight: FontWeight.w400, color: AppColors.grey600)),
                    ],
                  ),
                ),
                const Gap(8),
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey500),
              ],
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        key: const Key('home-coming-up'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Head(title: tr.backComingUp, action: tr.backAllReminders, actionKey: const Key('home-all-reminders'), onAction: () => RemindersScreen.open(context)),
          const Gap(12),
          KitCard(
            padding: EdgeInsets.zero,
            borderColor: AppColors.border,
            child: Column(
              children: [
                for (final (i, r) in shown.indexed) ...[
                  if (i > 0) const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                  Builder(builder: (context) {
                    // The day is part of the line under the title; a stage's line doesn't carry it, so it is added.
                    final day = dayText(r.at, now);
                    return row(
                      key: Key('home-coming-${r.agreementId}'),
                      icon: r.countdown ? PhosphorIconsDuotone.magnifyingGlass : PhosphorIconsDuotone.calendarCheck,
                      warn: r.countdown,
                      title: r.title,
                      sub: r.sub.contains(day) ? r.sub : '${r.sub} · $day',
                      onTap: () => AgreementDetailsRoute(id: r.agreementId).push<void>(context),
                    );
                  }),
                ],
                if (suggestion != null) ...[
                  if (shown.isNotEmpty) const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                  row(
                    key: const Key('home-coming-suggestion'),
                    icon: PhosphorIconsDuotone.gift,
                    warn: false,
                    title: suggestion.title,
                    sub: suggestion.sub,
                    onTap: () => RemindersScreen.open(context),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
