import 'package:cleer/domain/providers/bring/bring_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, myStorefrontProvider;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart' show sellerProfileProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Bring buyers (design Bring-1..4). Sellers tell the people who already buy from them, from their own
/// WhatsApp. Reached from Business tools → "Bring your customers".

Future<void> _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

Widget _loading() => const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: AppColors.brandDeep)));

/// The shop link that goes in one customer's message. The token lets Cleer count that the shop was opened.
String bringLink(String handle, String token) => '${AppConfig.publicBaseUrl}/s/$handle?b=$token';

/// Opens WhatsApp with the message ready; the seller picks the customer there. Nothing is sent by Cleer.
Future<void> openWhatsApp(BuildContext context, WidgetRef ref, String text) async {
  if (ref.read(guestModeProvider)) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sellBringGuestNoSend)));
    return;
  }
  try {
    await launchUrl(Uri.https('wa.me', '/', {'text': text}), mode: LaunchMode.externalApplication);
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sellBringNoWhatsApp)));
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.s});
  final BringStatus s;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: s.milestone == 0 ? 0 : s.toward / s.milestone, minHeight: 8, color: AppColors.brandDeep, backgroundColor: AppColors.surfaceSoft),
        ),
        const Gap(6),
        Text(tr.sellBringToward(s.toward, s.milestone), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      ]);
}

/// Bring-1: the seller's programme. Counts are real; the fee-free reward itself is not switched on yet.
class BringRewardsScreen extends ConsumerWidget {
  const BringRewardsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bringStatusProvider);
    final earn = [
      (tr.sellBringEarnFirst, tr.sellBringEarnFirstValue(CleerRules.bringFirstSaleFreeSales)),
      (tr.sellBringEarnMilestone(CleerRules.bringMilestoneBuyers), tr.sellBringEarnMilestoneValue(CleerRules.bringMilestoneFreeSales)),
      (tr.sellBringEarnAgain, tr.sellBringEarnAgainValue),
    ];
    return FlowPage(
      title: tr.sellBringTitle,
      listenText: tr.sellBringSub,
      primaryKey: const Key('bring-tell'),
      primaryLabel: tr.sellBringTellTitle,
      onPrimary: () => _push(context, const BringTellScreen()),
      children: [
        FlowHeading(tr.sellBringTitle, sub: tr.sellBringSub),
        ...async.when(
          loading: () => [_loading()],
          error: (e, _) => [RequestFailureView(error: e, onRetry: () => ref.invalidate(bringStatusProvider))],
          data: (s) => [
            KitCard(
              key: const Key('bring-progress'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.sellBringNewBuyers, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                const Gap(4),
                Text('${s.newBuyers}', style: context.typo.headlineMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
                const Gap(4),
                Text(tr.sellBringNext(s.toNext, CleerRules.bringMilestoneFreeSales), style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
                const Gap(10),
                _Progress(s: s),
              ]),
            ),
            if (!s.rewardsOpen) ...[const Gap(8), KitNote(key: const Key('bring-not-yet'), text: tr.sellBringNotYet, caution: true)],
          ],
        ),
        const Gap(16),
        FlowLabel(tr.sellBringEarnTitle),
        KitCard(
          child: Column(children: [for (final (what, value) in earn) FlowRow(what, value)]),
        ),
        const Gap(16),
        for (final (key, icon, title, sub, go) in <(String, IconData, String, String, VoidCallback)>[
          ('bring-tell-card', PhosphorIconsDuotone.whatsappLogo, tr.sellBringTellTitle, tr.sellBringTellSub, () => _push(context, const BringTellScreen())),
          ('bring-poster', PhosphorIconsDuotone.qrCode, tr.sellBringPoster, tr.sellBringPosterSub, () => SellerBadgeRoute().push(context)),
          ('bring-adverts', PhosphorIconsDuotone.megaphone, tr.sellBringAdverts, tr.sellBringAdvertsSub, () => PaymentLinksRoute().push(context)),
        ]) ...[
          KitCard(key: Key(key), onTap: go, child: _LinkRow(icon: icon, title: title, sub: sub)),
          const Gap(8),
        ],
        KitNote(text: tr.sellBringFair),
        const Gap(8),
        KitCard(
          key: const Key('bring-results'),
          onTap: () => _push(context, const BringResultsScreen()),
          child: _LinkRow(icon: PhosphorIconsDuotone.chartBar, title: tr.sellBringResultsTitle, sub: tr.sellBringResultsSub),
        ),
      ],
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.icon, required this.title, required this.sub});
  final IconData icon;
  final String title, sub;
  @override
  Widget build(BuildContext context) => Row(children: [
        KitIconBox(icon),
        const Gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          ]),
        ),
        const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: AppColors.grey600),
      ]);
}

String _customerLine(BringCustomer c) {
  if (!c.canTell && c.toldAt != null) return tr.sellBringToldDaysAgo(DateTime.now().difference(c.toldAt!).inDays);
  if (c.kind == BringCustomerKind.started) return tr.sellBringStartedOrder;
  return c.orders > 1 ? tr.sellBringOrderedTimes(c.orders) : tr.sellBringOrderedOnce;
}

/// Bring-2: pick who to tell. The message goes from the seller's own WhatsApp, one customer at a time.
class BringTellScreen extends HookConsumerWidget {
  const BringTellScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bringCustomersProvider);
    final store = ref.watch(myStorefrontProvider).value;
    final storeName = store?.name ?? '';
    // Bring-2-Tell: "Hello! It's Bimbo from Bimbo's Bakes…", with the owner's first name when their ID name is known.
    final owner = (store?.verifiedSellerName ?? '').trim().split(' ').first;
    final message = useTextEditingController(text: owner.isEmpty || owner == storeName ? tr.sellBringMessage(storeName) : tr.sellBringMessageNamed(owner, storeName));
    useListenable(message);
    final picked = useState<Set<String>>({});
    final busy = useState(false);
    final open = (async.value ?? const <BringCustomer>[]).where((c) => c.canTell).toList();
    final allPicked = open.isNotEmpty && open.every((c) => picked.value.contains(c.id));

    Future<void> send() async {
      busy.value = true;
      try {
        final r = await bringTell(ref, picked.value.toList());
        if (!context.mounted) return;
        picked.value = {};
        await _push(context, BringSendScreen(handle: r.handle, message: message.text.trim(), sends: r.sends));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final n = picked.value.length;
    return FlowPage(
      title: tr.sellBringTellTitle,
      listenText: tr.sellBringTellHeadingSub,
      primaryKey: const Key('bring-send'),
      primaryLabel: n == 0 ? tr.sellBringPickSomeone : tr.sellBringSendTo(n),
      onPrimary: n == 0 || busy.value || message.text.trim().isEmpty ? null : send,
      children: [
        FlowHeading(tr.sellBringTellTitle, sub: tr.sellBringTellHeadingSub),
        FlowLabel(tr.sellBringYourMessage),
        KitCard(
          child: TextField(
            key: const Key('bring-message'),
            controller: message,
            minLines: 3,
            maxLines: 7,
            maxLength: 500,
            decoration: InputDecoration(border: InputBorder.none, isDense: true, helperText: tr.sellBringLinkAdded),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('bring-preview'),
            onPressed: () => _push(context, BringMessagePreviewScreen(storeName: storeName, handle: store?.handle, message: message.text.trim())),
            icon: const PhosphorIcon(PhosphorIconsBold.eye, size: 16),
            label: Text(tr.sellBringSeeWhatTheyGet),
          ),
        ),
        const Gap(8),
        FlowLabel(tr.sellBringCustomers),
        ...async.when(
          loading: () => [_loading()],
          error: (e, _) => [RequestFailureView(error: e, onRetry: () => ref.invalidate(bringCustomersProvider))],
          data: (list) => list.isEmpty
              ? [KitNote(key: const Key('bring-no-customers'), text: tr.sellBringNoCustomers)]
              : [
                  Row(children: [
                    if (allPicked) Text(tr.sellBringAllSelected, key: const Key('bring-all-selected'), style: context.typo.bodySmall.copyWith(color: AppColors.green700, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    TextButton(
                      key: const Key('bring-all'),
                      onPressed: open.isEmpty ? null : () => picked.value = allPicked ? {} : {for (final c in open) c.id},
                      child: Text(allPicked ? tr.sellBringClear : tr.sellBringSelectAll),
                    ),
                  ]),
                  KitCard(
                    padding: EdgeInsets.zero,
                    child: Column(children: [
                      for (final c in list)
                        CheckboxListTile(
                          key: Key('bring-c-${c.id}'),
                          value: picked.value.contains(c.id),
                          onChanged: c.canTell
                              ? (v) => picked.value = v == true ? {...picked.value, c.id} : ({...picked.value}..remove(c.id))
                              : null,
                          activeColor: AppColors.brandDeep,
                          title: Text(c.firstName, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600)),
                          subtitle: Text(_customerLine(c), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                          secondary: CircleAvatar(
                            backgroundColor: AppColors.brandTint,
                            child: Text(c.firstName.isEmpty ? '?' : c.firstName.substring(0, 1).toUpperCase(), style: context.typo.labelLarge.copyWith(color: AppColors.brandDeep)),
                          ),
                        ),
                    ]),
                  ),
                ],
        ),
        const Gap(12),
        KitNote(text: tr.sellBringNeverMessages, caution: true),
      ],
    );
  }
}

/// After Bring-2: one WhatsApp message per customer, each with its own link, ticked off as the seller goes.
class BringSendScreen extends HookConsumerWidget {
  const BringSendScreen({super.key, required this.handle, required this.message, required this.sends});
  final String handle, message;
  final List<BringSend> sends;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opened = useState<Set<String>>({});
    return FlowPage(
      title: tr.sellBringSendTitle,
      primaryKey: const Key('bring-done'),
      primaryLabel: tr.sellBringDone,
      onPrimary: () => Navigator.of(context).pop(),
      children: [
        FlowHeading(tr.sellBringSendHeading(sends.length), sub: tr.sellBringSendSub),
        if (sends.isEmpty) KitNote(text: tr.sellBringNothingToSend, caution: true),
        for (final s in sends) ...[
          KitCard(
            child: Row(children: [
              Expanded(child: Text(s.firstName, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
              FilledButton.tonalIcon(
                key: Key('bring-open-${s.token}'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () async {
                  opened.value = {...opened.value, s.token};
                  await openWhatsApp(context, ref, '$message ${bringLink(handle, s.token)}');
                },
                icon: PhosphorIcon(opened.value.contains(s.token) ? PhosphorIconsBold.check : PhosphorIconsBold.whatsappLogo, size: 16),
                label: Text(opened.value.contains(s.token) ? tr.sellBringOpenedWhatsApp : tr.sellBringOpenWhatsApp),
              ),
            ]),
          ),
          const Gap(8),
        ],
      ],
    );
  }
}

/// Bring-3: what the customer sees in WhatsApp: a message from someone they know, with the shop's card.
class BringMessagePreviewScreen extends ConsumerWidget {
  const BringMessagePreviewScreen({super.key, required this.storeName, required this.message, this.handle});
  final String storeName, message;
  final String? handle;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = handle == null ? null : ref.watch(sellerProfileProvider(handle!)).value;
    final trust = profile?.trust;
    return FlowPage(
      title: tr.sellBringPreviewTitle,
      children: [
        FlowHeading(tr.sellBringPreviewTitle, sub: tr.sellBringPreviewSub),
        KitCard(
          color: AppColors.surfaceMuted,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.sellBringPreviewFrom(storeName), style: context.typo.labelMedium.copyWith(color: AppColors.grey700)),
            const Gap(10),
            Container(
              key: const Key('bring-bubble'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                KitCard(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    const KitIconBox(PhosphorIconsDuotone.shieldCheck, size: 34),
                    const Gap(10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(storeName, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                        Text(trust == null ? tr.sellBringPaySafely : tr.sellBringTrustLine('$trust'), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                      ]),
                    ),
                  ]),
                ),
                const Gap(8),
                Text(message, style: context.typo.bodyMedium.copyWith(color: AppColors.grey1000)),
              ]),
            ),
          ]),
        ),
        const Gap(12),
        KitNote(text: tr.sellBringPreviewWhy),
      ],
    );
  }
}

/// Bring-4: who was told, who opened the shop, who paid, and progress toward the next reward.
class BringResultsScreen extends HookConsumerWidget {
  const BringResultsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bringStatusProvider);
    final busy = useState<String?>(null);
    Future<void> nudge(BringResult r) async {
      busy.value = r.id;
      try {
        final n = await bringNudge(ref, r.id);
        if (!context.mounted) return;
        final store = ref.read(myStorefrontProvider).value;
        await openWhatsApp(context, ref, '${tr.sellBringNudgeMessage(store?.name ?? '')} ${bringLink(n.handle, n.send.token)}');
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = null;
      }
    }

    return FlowPage(
      title: tr.sellBringResultsTitle,
      children: async.when(
        loading: () => [_loading()],
        error: (e, _) => [RequestFailureView(error: e, onRetry: () => ref.invalidate(bringStatusProvider))],
        data: (s) => [
          FlowHeading(tr.sellBringResultsTitle),
          KitStats(key: const Key('bring-counts'), items: [('${s.told}', tr.sellBringTold), ('${s.opened}', tr.sellBringOpened), ('${s.paid}', tr.sellBringPaid)]),
          const Gap(12),
          if (s.results.isEmpty) KitNote(key: const Key('bring-no-results'), text: tr.sellBringNoResults),
          for (final r in s.results) ...[
            KitCard(
              key: Key('bring-r-${r.id}'),
              onTap: r.agreementId == null ? null : () => AgreementDetailsRoute(id: r.agreementId!).push(context),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(switch (r.state) {
                      BringState.paid => tr.sellBringRowPaid(r.firstName, naira(r.amount ?? 0)),
                      BringState.opened => tr.sellBringRowOpened(r.firstName),
                      BringState.sent => tr.sellBringRowSent(r.firstName),
                    }, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                    Text(switch (r.state) {
                      BringState.paid => r.newBuyer ? tr.sellBringRowNewSub : tr.sellBringRowReturningSub,
                      BringState.opened => tr.sellBringRowOpenedSub,
                      BringState.sent => tr.sellBringToldDaysAgo(r.sentAt == null ? 0 : DateTime.now().difference(r.sentAt!).inDays),
                    }, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                  ]),
                ),
                const Gap(8),
                if (r.state == BringState.paid)
                  KitPill(r.newBuyer ? tr.sellBringNewBuyer : tr.sellBringReturning, tone: r.newBuyer ? KitTone.good : KitTone.neutral)
                else if (r.state == BringState.opened && r.canNudge)
                  TextButton(key: Key('bring-nudge-${r.id}'), onPressed: busy.value == null ? () => nudge(r) : null, child: Text(tr.sellBringNudge)),
              ]),
            ),
            const Gap(8),
          ],
          const Gap(8),
          KitCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.sellBringTowardFree(CleerRules.bringMilestoneFreeSales), style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              const Gap(8),
              _Progress(s: s),
            ]),
          ),
          const Gap(12),
          KitNote(text: tr.sellBringNudgeOnce),
        ],
      ),
    );
  }
}
