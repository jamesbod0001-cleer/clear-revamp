import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy2.dart';
import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/storefront/reorder/reorder_screen.dart';
import 'package:cleer/ui/storefront/widgets/wanted_near_you_screen.dart'
    show wantedNearYouProvider;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// One dated thing on an open deal: the check window closing, a stage due, or a delivery date.
typedef DealReminder = ({
  String agreementId,
  String title,
  String sub,
  DateTime at,
  bool countdown,
});

/// Back-3-Reminders, "About your open deals": what is coming up on the person's open deals, soonest first, from what
/// each deal already carries. A buyer's check window closing counts down in hours.
List<DealReminder> dealReminders(
  List<Agreement> deals,
  String? userId,
  DateTime now,
) {
  final out = <DealReminder>[];
  for (final a in deals) {
    final id = a.id;
    if (id == null) continue;
    final buyer = (a.senderId ?? a.sender?.id) == userId;
    final checkEnds = a.releaseEligibleAt;
    if (buyer &&
        a.status == AgreementStatus.readyForRelease &&
        checkEnds != null &&
        checkEnds.isAfter(now)) {
      out.add((
        agreementId: id,
        title: tr.buy2RemCheck(a.description),
        sub: tr.buy2RemCheckSub(dayText(checkEnds, now, withTime: true)),
        at: checkEnds,
        countdown: true,
      ));
      continue;
    }
    if (!const [
      AgreementStatus.funded,
      AgreementStatus.inProgress,
    ].contains(a.status)) {
      continue;
    }
    final stageAt = a.activeMilestoneExpectedReleaseDate;
    if (a.activeMilestoneName != null &&
        stageAt != null &&
        stageAt.isAfter(now)) {
      out.add((
        agreementId: id,
        title: a.activeMilestoneName!,
        sub: tr.buy2RemStageSub(
          a.description,
          naira(a.activeMilestoneAmount ?? a.amount),
        ),
        at: stageAt,
        countdown: false,
      ));
      continue;
    }
    final due = a.expectedReleaseDate;
    if (due != null && due.isAfter(now)) {
      final day = dayText(due, now);
      out.add((
        agreementId: id,
        title: a.description,
        sub: buyer ? tr.buy2RemDueBuyer(day) : tr.buy2RemDueSeller(day),
        at: due,
        countdown: false,
      ));
    }
  }
  out.sort((x, y) => x.at.compareTo(y.at));
  return out;
}

/// "Today", "Tomorrow" or "Tue 15 Dec", with the time when asked.
String dayText(DateTime at, DateTime now, {bool withTime = false}) {
  final l = at.toLocal(), n = now.toLocal();
  final days = DateUtils.dateOnly(l).difference(DateUtils.dateOnly(n)).inDays;
  final day = days == 0
      ? tr.buy2Today
      : days == 1
      ? tr.buy2Tomorrow
      : DateFormat('EEE d MMM').format(l);
  return withTime ? '$day, ${DateFormat.jm().format(l)}' : day;
}

/// Back-3-Reminders, "Dates you might want": what a signed-in buyer may want again soon, from their own finished shop
/// orders (growth action reminderSuggestions, shared/reminder-suggestions.ts). The server sends none when suggestions
/// are off. The preview keeps [SampleBuy2.suggestions].
final reminderSuggestionsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      if (ref.watch(guestModeProvider)) return const [];
      final r = await runGrowth(
        ref.read(growthRepositoryProvider),
        'reminderSuggestions',
      );
      return [
        for (final item in (r is Map ? r['items'] : null) as List? ?? const [])
          if (item is Map && item['agreementId'] is String)
            Map<String, dynamic>.from(item),
      ];
    });

/// One suggestion as a row: "Fade at Sunny Cuts · You usually go every 3 weeks · This week", or
/// "Red velvet from Bimbo's Bakes · You ordered this last year · In 2 weeks".
({String title, String sub, String tag}) suggestionRow(
  Map<String, dynamic> s,
  DateTime now,
) {
  final item = '${s['title'] ?? ''}', store = '${s['storeName'] ?? ''}';
  final service = s['category'] == 'service_work';
  final weeks = (s['everyWeeks'] as num?)?.toInt();
  final at = DateTime.tryParse('${s['nextAt'] ?? ''}');
  final days = at == null
      ? 0
      : DateUtils.dateOnly(
          at.toLocal(),
        ).difference(DateUtils.dateOnly(now.toLocal())).inDays;
  return (
    title: store.isEmpty
        ? item
        : service
        ? tr.buy2RemAtStore(item, store)
        : tr.buy2RemFromStore(item, store),
    sub: s['kind'] == 'repeat' && weeks != null
        ? (service ? tr.buy2RemEveryVisit(weeks) : tr.buy2RemEveryOrder(weeks))
        : tr.buy2RemLastYear,
    tag: days <= 7 ? tr.buy2RemThisWeek : tr.buy2RemInWeeks((days / 7).ceil()),
  );
}

/// A seller's listings to restock: sold out first, then those at or under [CleerRules.lowStockAt].
List<StoreListing> listingsToRestock(Storefront? shop) {
  final physical = [
    for (final l in shop?.listings ?? const <StoreListing>[])
      if (l.active &&
          l.category == 'physical_goods' &&
          !l.isBundle &&
          l.stock != null &&
          l.stock! <= CleerRules.lowStockAt &&
          l.preOrderDeliveryDate == null)
        l,
  ];
  physical.sort((a, b) => a.stock!.compareTo(b.stock!));
  return physical;
}

class RemindersScreen extends HookConsumerWidget {
  const RemindersScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const RemindersScreen()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final now = DateTime.now();
    final deals = ref.watch(userOngoingAgreementsProvider);
    final me = ref.watch(userProfileProvider).value?.id;
    final upcoming = dealReminders(
      deals.value ?? const [],
      me,
      now,
    ).take(5).toList();
    final shop = guest ? null : ref.watch(myStorefrontProvider).value;
    final settings = ref.watch(notificationSettingsProvider).value;
    final local = useState<Map<String, bool>?>(null);
    final reminders =
        local.value ??
        settings?.reminders ??
        NotificationSettings.defaultReminders;
    final busy = useState(false);
    final sells = guest || shop != null;
    final wanted = sells && !guest
        ? ref.watch(wantedNearYouProvider).value
        : null;
    final wantedCount = guest
        ? SampleBuy2.wantedNearYou
        : [
            for (final p in wanted?['posts'] as List? ?? const [])
              if (p is Map && p['myOffer'] == null) p,
          ].length;
    final restock = guest
        ? const <StoreListing>[]
        : listingsToRestock(shop).take(2).toList();
    final suggestions = guest
        ? const <Map<String, dynamic>>[]
        : ref.watch(reminderSuggestionsProvider).value ??
              const <Map<String, dynamic>>[];

    Future<void> set(String key, bool on) async {
      if (guest) {
        local.value = {...reminders, key: on};
        return;
      }
      if (busy.value) return;
      busy.value = true;
      local.value = {...reminders, key: on};
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'reminderSet', {
          'key': key,
          'enabled': on,
        });
        ref.invalidate(notificationSettingsProvider);
        if (key == 'suggestions') ref.invalidate(reminderSuggestionsProvider);
      } catch (e) {
        local.value = null;
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(failureText(e))));
        }
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    String hour(int h) => DateFormat.j().format(DateTime(2000, 1, 1, h));

    return FlowPage(
      title: tr.buy2RemTitle,
      children: [
        _Section(tr.buy2RemOpenDeals),
        if (deals.isLoading && upcoming.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(color: AppColors.brandDeep),
            ),
          )
        else if (upcoming.isEmpty)
          KitNote(text: tr.buy2RemNoDeals)
        else
          for (final r in upcoming)
            _Row(
              key: Key('rem-deal-${r.agreementId}'),
              icon: r.countdown
                  ? PhosphorIconsDuotone.magnifyingGlass
                  : PhosphorIconsDuotone.calendarCheck,
              title: r.title,
              sub: r.sub,
              tag: r.countdown
                  ? tr.buy2HoursLeft(r.at.difference(now).inHours.clamp(0, 999))
                  : dayText(r.at, now),
              warn: r.countdown,
              onTap: () =>
                  AgreementDetailsRoute(id: r.agreementId).push<void>(context),
            ),
        // Dated suggestions come from past orders: a usual visit coming round, or something bought a year ago.
        if (guest && reminders['suggestions'] == true) ...[
          _Section(tr.buy2RemDates),
          for (final s in SampleBuy2.suggestions())
            _Row(
              icon: PhosphorIconsDuotone.gift,
              title: s.title,
              sub: s.sub,
              tag: s.tag,
            ),
        ] else if (!guest &&
            reminders['suggestions'] == true &&
            suggestions.isNotEmpty) ...[
          _Section(tr.buy2RemDates),
          for (final s in suggestions)
            Builder(
              builder: (context) {
                final row = suggestionRow(s, now);
                return _Row(
                  key: Key('rem-suggest-${s['agreementId']}'),
                  icon: s['kind'] == 'repeat'
                      ? PhosphorIconsDuotone.arrowsClockwise
                      : PhosphorIconsDuotone.gift,
                  title: row.title,
                  sub: row.sub,
                  tag: row.tag,
                  onTap: () =>
                      ReorderScreen.open(context, s['agreementId'] as String),
                );
              },
            ),
        ],
        if (sells && (restock.isNotEmpty || wantedCount > 0 || guest)) ...[
          _Section(tr.buy2RemSell),
          if (guest)
            _Row(
              icon: PhosphorIconsDuotone.package,
              title: tr.buy2RemLow(SampleBuy2.lowStock.title),
              sub: tr.buy2RemLowSub(SampleBuy2.lowStock.stock),
              tag: tr.buy2RemRestock,
              onTap: () => guestGuard(context, ref, () {}),
            ),
          for (final l in restock)
            _Row(
              key: Key('rem-restock-${l.id}'),
              icon: PhosphorIconsDuotone.package,
              title: l.stock == 0
                  ? tr.buy2RemSoldOut(l.title)
                  : tr.buy2RemLow(l.title),
              sub: l.stock == 0
                  ? tr.buy2RemSoldOutSub
                  : tr.buy2RemLowSub(l.stock!),
              tag: tr.buy2RemRestock,
              warn: l.stock == 0,
              onTap: () => StorefrontRoute().push<void>(context),
            ),
          if (wantedCount > 0)
            _Row(
              key: const Key('rem-wanted'),
              icon: PhosphorIconsDuotone.megaphone,
              title: tr.buy2RemWanted(wantedCount),
              sub: tr.buy2RemWantedSub,
              tag: tr.buy2RemNew,
              onTap: () => guestGuard(
                context,
                ref,
                () => WantedNearYouRoute().push<void>(context),
              ),
            ),
        ],
        const Gap(16),
        KitCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(
            children: [
              SwitchListTile(
                key: const Key('rem-suggestions'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  tr.buy2RemSuggestions,
                  style: context.typo.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(tr.buy2RemSuggestionsSub),
                value: reminders['suggestions'] ?? true,
                onChanged: busy.value ? null : (v) => set('suggestions', v),
              ),
              const Divider(height: 1),
              SwitchListTile(
                key: const Key('rem-quiet'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  tr.buy2RemQuiet,
                  style: context.typo.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  tr.buy2RemQuietSub(
                    hour(CleerRules.quietFromHour),
                    hour(CleerRules.quietToHour),
                  ),
                ),
                value: reminders['quietHours'] ?? true,
                onChanged: busy.value ? null : (v) => set('quietHours', v),
              ),
            ],
          ),
        ),
        const Gap(10),
        Text(
          tr.buy2RemFooter(CleerRules.suggestionsPerDay),
          style: context.typo.bodySmall.copyWith(color: AppColors.grey600),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Text(
      text,
      style: context.typo.titleSmall.copyWith(
        fontWeight: FontWeight.w600,
        color: AppColors.grey1000,
      ),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.title,
    required this.sub,
    required this.tag,
    this.warn = false,
    this.onTap,
  });
  final IconData icon;
  final String title, sub, tag;
  final bool warn;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: KitCard(
      onTap: onTap,
      child: Row(
        children: [
          KitIconBox(icon),
          const Gap(10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: context.typo.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.grey1000,
                  ),
                ),
                Text(
                  sub,
                  style: context.typo.bodySmall.copyWith(
                    color: AppColors.grey600,
                  ),
                ),
              ],
            ),
          ),
          const Gap(8),
          KitPill(tag, tone: warn ? KitTone.warn : KitTone.neutral),
        ],
      ),
    ),
  );
}
