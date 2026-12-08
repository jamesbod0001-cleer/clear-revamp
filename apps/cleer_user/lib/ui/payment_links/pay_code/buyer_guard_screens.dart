import 'package:cleer/domain/providers/payment_link/pay_code_provider.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_common.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_entry_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Guard-4-Buyer: who the buyer is paying, with the seller's live photo, and "Is this the seller you saw?".
/// Shown at the top of the checkout for a link with a pay code; the rest of the checkout opens on "Yes".
class SellerCheckCard extends StatelessWidget {
  const SellerCheckCard({super.key, required this.link, required this.onSame, required this.onDifferent});
  final PaymentLink link;
  final VoidCallback onSame, onDifferent;

  @override
  Widget build(BuildContext context) {
    final s = link.seller;
    final name = s?.business ?? s?.name ?? '';
    final photo = link.proofPhoto;
    final at = link.proofAt;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FlowLabel(tr.sellBuyerYouArePaying),
      KitCard(
        key: const Key('guard-buyer-seller'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(radius: 22, backgroundColor: AppColors.brandTint, child: Text('${s?.trust ?? '–'}', style: context.typo.titleSmall.copyWith(color: AppColors.brandDeep))),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: context.typo.titleMedium.copyWith(color: AppColors.grey1000)),
                Text(
                  [
                    if (s?.trust != null) tr.sellBuyerTrust('${s!.trust}', trustWord(s.trust)),
                    tr.sellBuyerSales('${s?.completed ?? 0}'),
                    if (s?.since != null) tr.sellBuyerSince(s!.since!),
                  ].join(' · '),
                  style: context.typo.bodySmall.copyWith(color: AppColors.grey700),
                ),
              ]),
            ),
          ]),
          const Gap(10),
          KitChips(children: [
            if (s?.verified == true) KitPill(tr.sellBuyerIdVerified, tone: KitTone.good, icon: PhosphorIconsBold.sealCheck),
            KitPill(tr.sellBuyerPaidOwnName, tone: KitTone.good, icon: PhosphorIconsBold.bank),
            if (photo != null) KitPill(tr.sellBuyerPhotoChecked, tone: KitTone.good, icon: PhosphorIconsBold.camera),
          ]),
        ]),
      ),
      const Gap(10),
      PayCodeItemCard(title: link.title, amount: link.amount),
      if (photo != null) ...[
        const Gap(10),
        KitCard(
          key: const Key('guard-buyer-photo'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.sellBuyerLivePhoto, style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w600)),
            if (at != null) Text(tr.sellBuyerLivePhotoTaken(DateFormat('EEE d MMM, h:mm a').format(at)), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
            const Gap(8),
            StoredPhoto(photo, height: 180),
          ]),
        ),
      ],
      const Gap(14),
      FlowHeading(tr.sellBuyerSameSeller, sub: tr.sellBuyerSameSellerSub),
      KitPrimaryButton(key: const Key('guard-buyer-yes'), label: tr.sellBuyerYes, onPressed: onSame),
      const Gap(6),
      TextButton(key: const Key('guard-buyer-no'), onPressed: onDifferent, child: Text(tr.sellBuyerNo)),
    ]);
  }
}

/// Guard-5-Stop: the name on the advert isn't the name on this code. Don't pay; report it.
class NamesDontMatchScreen extends HookConsumerWidget {
  const NamesDontMatchScreen({super.key, required this.link});
  final PaymentLink link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saw = useTextEditingController();
    useListenable(saw);
    final busy = useState(false);
    final reported = useState(false);
    final paused = useState(false);
    final pays = link.seller?.business ?? link.seller?.name ?? '';

    Future<void> report() async {
      busy.value = true;
      try {
        paused.value = await reportPayCode(ref, link.id, saw.text.trim());
        reported.value = true;
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    if (reported.value && paused.value) return PausedCodePage(link: link);
    return FlowPage(
      title: tr.sellStopTitle,
      listenText: tr.sellStopBody,
      primaryKey: const Key('guard-stop-report'),
      primaryLabel: reported.value ? null : tr.sellStopReport,
      onPrimary: busy.value ? null : report,
      secondaryLabel: tr.sellStopTypedWrong,
      onSecondary: () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const PayCodeEntryScreen())),
      children: [
        const Center(child: KitIconBox(PhosphorIconsFill.handPalm, bg: AppColors.errorLight, fg: AppColors.error, size: 64)),
        const Gap(12),
        FlowHeading(tr.sellStopHeading, sub: tr.sellStopBody),
        KitCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              key: const Key('guard-stop-saw'),
              controller: saw,
              maxLength: 60,
              decoration: InputDecoration(labelText: tr.sellStopSawLabel, counterText: ''),
            ),
            const Gap(8),
            FlowRow(tr.sellStopThisCodePays, pays, valueColor: AppColors.error),
          ]),
        ),
        FlowLabel(tr.sellStopWhatToDo),
        KitCard(
          child: Column(children: [
            GuardCheckRow(title: tr.sellStop1Title, subtitle: tr.sellStop1Body, tone: KitTone.info, icon: PhosphorIconsFill.numberCircleOne),
            GuardCheckRow(title: tr.sellStop2Title, subtitle: tr.sellStop2Body, tone: KitTone.info, icon: PhosphorIconsFill.numberCircleTwo),
            GuardCheckRow(title: tr.sellStop3Title, subtitle: tr.sellStop3Body('${CleerRules.payCodeReportsToPause}'), tone: KitTone.info, icon: PhosphorIconsFill.numberCircleThree),
          ]),
        ),
        const Gap(12),
        if (reported.value)
          KitBanner(key: const Key('guard-stop-reported'), tone: KitTone.good, text: tr.sellStopReported)
        else
          KitNote(text: tr.sellStopNotCharged),
      ],
    );
  }
}

/// Guard-6-Paused: the code was paused after reports or a copy. Shown in place of the checkout.
class PausedCodePage extends HookConsumerWidget {
  const PausedCodePage({super.key, required this.link, this.embedded = false});
  final PaymentLink link;
  /// Drawn inside the checkout's own page rather than as a page of its own.
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final watching = useState(false);
    final signedIn = ref.watch(userProfileProvider).value != null;

    Future<void> watch() async {
      if (!signedIn) {
        CreateAccountRoute(redirectTo: GoRouterState.of(context).uri.toString()).go(context);
        return;
      }
      try {
        await ref.read(payCodeActionsProvider).watch(link.id);
        watching.value = true;
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    final children = <Widget>[
      const Center(child: KitIconBox(PhosphorIconsFill.pauseCircle, bg: AppColors.amberTint, fg: AppColors.amberStrong, size: 64)),
      const Gap(12),
      FlowHeading(tr.sellPausedHeading, sub: tr.sellPausedBody),
      KitBanner(tone: KitTone.bad, text: tr.sellPausedDontPayOther),
      const Gap(10),
      KitCard(
        child: GuardCheckRow(title: tr.sellPausedAlreadyPaidTitle, subtitle: tr.sellPausedAlreadyPaidBody, tone: KitTone.good, icon: PhosphorIconsFill.shieldCheck),
      ),
      const Gap(10),
      KitCard(
        key: const Key('guard-paused-watch'),
        onTap: watching.value ? null : watch,
        child: GuardCheckRow(
          title: watching.value ? tr.sellPausedWatching : tr.sellPausedTellMe,
          subtitle: watching.value ? tr.sellPausedWatchingSub : tr.sellPausedTellMeSub,
          tone: watching.value ? KitTone.good : KitTone.info,
          icon: PhosphorIconsFill.bellRinging,
        ),
      ),
    ];
    void findAnother() => context.push(Uri(path: const NearbyStorefrontsRoute().location, queryParameters: {'q': link.title}).toString());
    if (embedded) {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
        ...children,
        const Gap(16),
        KitPrimaryButton(key: const Key('guard-paused-find'), label: tr.sellPausedFindOther, onPressed: findAnother),
      ]);
    }
    return FlowPage(
      title: tr.sellPausedTitle,
      listenText: tr.sellPausedBody,
      primaryKey: const Key('guard-paused-find'),
      primaryLabel: tr.sellPausedFindOther,
      onPrimary: findAnother,
      children: children,
    );
  }
}

/// A code that a person is still checking: nobody can pay into it yet.
class NotOpenYetView extends StatelessWidget {
  const NotOpenYetView({super.key, required this.link});
  final PaymentLink link;

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(16, 24, 16, 32), children: [
        const Center(child: KitIconBox(PhosphorIconsDuotone.hourglassMedium, size: 64)),
        const Gap(12),
        FlowHeading(tr.sellNotOpenHeading, sub: tr.sellNotOpenBody),
        PayCodeItemCard(title: link.title, amount: link.amount, line: link.seller?.business ?? link.seller?.name),
        const Gap(12),
        KitNote(text: tr.sellPausedDontPayOther, caution: true),
      ]);
}

/// The amount figure in the checkout's top line for a code: "₦45,000 · HEAD45".
String payCodeHeadline(PaymentLink link) => [if (link.amount != null) naira(link.amount!), ?link.payCode].join(' · ');
