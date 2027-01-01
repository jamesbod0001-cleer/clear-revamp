import 'package:cleer/domain/providers/payment_link/pay_code_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show heldInMemory, webSafeMaxWidth, webSafeQuality;
import 'package:cleer/ui/delivery/widgets/pick_photos_stub.dart' if (dart.library.js_interop) 'package:cleer/ui/delivery/widgets/pick_photos_web.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_common.dart';
import 'package:cleer/ui/trust/score_history_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

/// Guard-1-Create: the checks before a pay code, QR or button opens. Opened from the link's page and its kit.
class TurnOnPayCodeScreen extends HookConsumerWidget {
  const TurnOnPayCodeScreen({super.key, required this.linkId});
  final String linkId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(payCodeStatusProvider(linkId));
    final busy = useState(false);
    final s = status.value;
    if (s == null) {
      return FlowPage(title: tr.sellGuardCreateTitle, children: [
        if (status.hasError)
          RequestFailureView(error: status.error!, onRetry: () => ref.invalidate(payCodeStatusProvider(linkId)))
        else
          const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: AppColors.brandDeep))),
      ]);
    }
    final g = s.guard;
    final blocked = g.blockers.isNotEmpty;
    final hasProof = s.proofPhoto != null || s.state == PayCodeState.review;
    final needsPhotoNow = g.needsPhoto && !hasProof;

    Future<void> turnOn() async {
      busy.value = true;
      try {
        await ref.read(payCodeActionsProvider).turnOn(linkId);
        if (!context.mounted) return;
        final next = g.stateAfterTurnOn(hasProof: hasProof);
        if (next == PayCodeState.review) {
          await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => PayCodeReviewScreen(linkId: linkId, title: s.title)));
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sellGuardLiveNow)));
          Navigator.of(context).maybePop();
        }
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final photoWhy = g.band == PayCodeBand.newAccount ? tr.sellGuardPhotoWhyNew : tr.sellGuardPhotoWhyPrice(naira(CleerRules.payCodePhotoAbove));
    return FlowPage(
      title: tr.sellGuardCreateTitle,
      listenText: tr.sellGuardCreateIntro,
      primaryKey: const Key('guard-create-primary'),
      primaryLabel: s.open
          ? tr.sellGuardOpenKit
          : blocked
              ? null
              : needsPhotoNow
                  ? tr.sellGuardTakePhoto
                  : tr.sellGuardTurnOn,
      onPrimary: busy.value
          ? null
          : s.open
              ? () => Navigator.of(context).maybePop()
              : needsPhotoNow
                  ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LiveProofScreen(linkId: linkId, title: s.title)))
                  : turnOn,
      children: [
        FlowHeading(tr.sellGuardCreateHeading, sub: tr.sellGuardCreateIntro),
        PayCodeItemCard(title: s.title, amount: s.amount, line: s.payCode == null ? null : tr.sellPayCodeLine(s.payCode!)),
        const Gap(12),
        if (s.open) ...[
          KitBanner(tone: KitTone.good, title: tr.sellGuardLiveTitle, text: tr.sellGuardLiveBody),
          const Gap(12),
        ],
        if (s.state == PayCodeState.paused || s.state == PayCodeState.rejected) ...[
          KitBanner(tone: KitTone.bad, title: tr.sellGuardStoppedTitle, text: s.reviewNote ?? tr.sellGuardStoppedBody),
          const Gap(12),
        ],
        KitCard(
          child: Column(children: [
            GuardCheckRow(
              key: const Key('guard-check-id'),
              title: tr.sellGuardIdTitle,
              subtitle: g.blockers.contains(PayCodeBlocker.idNotVerified) ? tr.sellGuardIdMissing : tr.sellGuardIdDone,
              tone: g.blockers.contains(PayCodeBlocker.idNotVerified) ? KitTone.bad : KitTone.good,
              onTap: g.blockers.contains(PayCodeBlocker.idNotVerified) ? () => VerifyIdentityRoute().push(context) : null,
            ),
            GuardCheckRow(
              key: const Key('guard-check-bank'),
              title: tr.sellGuardBankTitle,
              subtitle: g.blockers.contains(PayCodeBlocker.noPayoutAccount)
                  ? tr.sellGuardBankMissing
                  : g.blockers.contains(PayCodeBlocker.payoutNotInName)
                      ? tr.sellGuardBankNotYours(s.payoutName ?? '')
                      : tr.sellGuardBankDone((s.payoutName ?? '').toUpperCase()),
              tone: g.blockers.contains(PayCodeBlocker.noPayoutAccount) || g.blockers.contains(PayCodeBlocker.payoutNotInName) ? KitTone.bad : KitTone.good,
              onTap: g.blockers.any((b) => b == PayCodeBlocker.noPayoutAccount || b == PayCodeBlocker.payoutNotInName) ? () => PayoutDestinationRoute().push(context) : null,
            ),
            if (g.needsPhoto)
              GuardCheckRow(
                key: const Key('guard-check-photo'),
                title: tr.sellGuardPhotoTitle,
                subtitle: hasProof ? tr.sellGuardPhotoDone : photoWhy,
                tone: hasProof ? KitTone.good : KitTone.warn,
              ),
            if (g.needsReview)
              GuardCheckRow(
                key: const Key('guard-check-review'),
                title: tr.sellGuardReviewTitle,
                subtitle: tr.sellGuardReviewHours('${CleerRules.payCodeReviewTarget.inHours}', '${CleerRules.payCodeReviewOpensHour}', '${CleerRules.payCodeReviewClosesHour}'),
                tone: s.open ? KitTone.good : KitTone.warn,
              ),
          ]),
        ),
        const Gap(12),
        if (g.blockers.contains(PayCodeBlocker.scoreTooLow))
          KitBanner(tone: KitTone.bad, text: tr.sellGuardScoreTooLow, action: tr.sellGuardSeeLimits, onAction: () => _limits(context))
        else if (g.blockers.contains(PayCodeBlocker.overLimit))
          KitBanner(tone: KitTone.warn, text: tr.sellGuardOverLimit(naira(g.maxPerBuyer ?? 0)), action: tr.sellGuardSeeLimits, onAction: () => _limits(context))
        else
          KitNote(text: tr.sellGuardStraightAway),
        const Gap(8),
        TextButton(key: const Key('guard-see-limits'), onPressed: () => _limits(context), child: Text(tr.sellGuardSeeLimits)),
      ],
    );
  }

  void _limits(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PayCodeLimitsScreen()));
}

/// Guard-2-Proof: a live photo of the item with today's code beside it, taken now, in Cleer.
class LiveProofScreen extends HookConsumerWidget {
  const LiveProofScreen({super.key, required this.linkId, required this.title});
  final String linkId, title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final codeFuture = useMemoized(() => ref.read(payCodeActionsProvider).challenge(linkId));
    final code = useFuture(codeFuture);
    final photo = useState<XFile?>(null);
    final takenAt = useState<DateTime?>(null);
    final busy = useState(false);
    // Read once per photo: reading it in build read the file and decoded the picture again on every redraw.
    final photoBytes = useMemoized(() => photo.value?.readAsBytes(), [photo.value]);

    Future<void> take() async {
      // Camera only: a gallery picture, a download or a screenshot must not pass.
      final files = kIsWeb
          ? (await pickPhotosInBrowser(camera: true, max: 1) ?? const <XFile>[])
          : [?await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: webSafeMaxWidth, imageQuality: webSafeQuality)];
      if (files.isEmpty || !context.mounted) return;
      photo.value = await heldInMemory(files.first);
      takenAt.value = DateTime.now();
    }

    Future<void> use() async {
      final f = photo.value;
      if (f == null) return;
      busy.value = true;
      try {
        final guest = ref.read(guestModeProvider);
        final key = guest ? '' : await ref.uploadProof(f, folder: 'storefronts', scope: 'paycode');
        await ref.read(payCodeActionsProvider).submitProof(linkId, key);
        if (!context.mounted) return;
        await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => PayCodeReviewScreen(linkId: linkId, title: title)));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final c = code.data;
    final stamp = takenAt.value ?? DateTime.now();
    return FlowPage(
      title: tr.sellGuardProofTitle,
      listenText: tr.sellGuardProofIntro,
      primaryKey: const Key('guard-proof-primary'),
      primaryLabel: photo.value == null ? tr.sellGuardTakePhoto : tr.sellGuardUsePhoto,
      onPrimary: c == null || busy.value ? null : (photo.value == null ? take : use),
      secondaryLabel: photo.value == null ? null : tr.sellGuardRetake,
      onSecondary: busy.value ? null : take,
      children: [
        FlowHeading(tr.sellGuardProofHeading, sub: tr.sellGuardProofIntro),
        if (code.hasError)
          RequestFailureView(error: code.error!, onRetry: () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => LiveProofScreen(linkId: linkId, title: title))))
        else ...[
          if (photo.value != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(children: [
                FutureBuilder(
                  future: photoBytes,
                  builder: (_, s) => s.data == null
                      ? const SizedBox(height: 260, child: ColoredBox(color: AppColors.grayComponent))
                      : Image.memory(s.data!, height: 260, width: double.infinity, fit: BoxFit.cover),
                ),
                Positioned(
                  left: 10,
                  bottom: 10,
                  child: KitPill('${c ?? ''} · ${DateFormat('EEE d MMM · h:mm a').format(stamp)}', tone: KitTone.neutral, icon: PhosphorIconsBold.camera),
                ),
              ]),
            )
          else
            KitCard(
              key: const Key('guard-proof-code'),
              child: Column(children: [
                Text(tr.sellGuardWriteCode, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800)),
                const Gap(10),
                if (c == null) const CircularProgressIndicator(color: AppColors.brandDeep) else BigCode(c, size: 40),
                const Gap(8),
                Text(tr.sellGuardCodeChanges, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
              ]),
            ),
          const Gap(12),
          KitNote(text: tr.sellGuardNoGallery, caution: true),
          const Gap(8),
          KitNote(text: tr.sellGuardBuyersSeePhoto),
        ],
      ],
    );
  }
}

/// Guard-3-Review: the code is being checked; it says "Not open yet" until then.
class PayCodeReviewScreen extends StatelessWidget {
  const PayCodeReviewScreen({super.key, required this.linkId, required this.title});
  final String linkId, title;

  @override
  Widget build(BuildContext context) => FlowPage(
        title: tr.sellGuardReviewScreenTitle,
        listenText: tr.sellGuardReviewHeading,
        primaryKey: const Key('guard-review-primary'),
        primaryLabel: tr.sellGuardSeeOtherLinks,
        onPrimary: () => PaymentLinksRoute().go(context),
        children: [
          Center(child: KitIconBox(PhosphorIconsDuotone.hourglassMedium, size: 64)),
          const Gap(14),
          Text(title, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: AppColors.grey700)),
          FlowHeading(tr.sellGuardReviewHeading, sub: tr.sellGuardReviewSub('${CleerRules.payCodeReviewTarget.inHours}')),
          FlowLabel(tr.sellGuardWhatWeLookAt),
          KitCard(
            child: Column(children: [
              for (final t in [tr.sellGuardLookPhoto, tr.sellGuardLookCopies, tr.sellGuardLookPrice, tr.sellGuardLookReports])
                GuardCheckRow(title: t, subtitle: '', tone: KitTone.neutral, icon: PhosphorIconsBold.magnifyingGlass),
            ]),
          ),
          const Gap(12),
          KitBanner(tone: KitTone.warn, text: tr.sellGuardNotOpenYet),
        ],
      );
}

/// Guard-7-Copied: Cleer paused another seller's code that used this seller's photos.
class CopiedAdvertScreen extends StatelessWidget {
  const CopiedAdvertScreen({super.key, required this.status, required this.alert});
  final PayCodeStatus status;
  final CopyAlert alert;

  @override
  Widget build(BuildContext context) => FlowPage(
        title: tr.sellGuardCopiedTitle,
        listenText: tr.sellGuardCopiedBody('${alert.photos}'),
        primaryLabel: tr.sellGuardNotMyPhotos,
        primaryKey: const Key('guard-copied-support'),
        onPrimary: () => HelpSupportRoute().push(context),
        children: [
          Text(status.title, style: context.typo.bodyMedium.copyWith(color: AppColors.grey700)),
          const Gap(4),
          FlowHeading(tr.sellGuardCopiedHeading, sub: tr.sellGuardCopiedBody('${alert.photos}')),
          KitCard(
            child: Column(children: [
              FlowRow(tr.sellGuardTheirCode, tr.sellGuardPausedUnderReview, valueColor: AppColors.error),
              FlowRow(tr.sellGuardYourCode, status.open ? tr.sellGuardStillWorking(status.payCode ?? '') : tr.sellGuardNotOpenShort, valueColor: AppColors.success),
              FlowRow(tr.sellGuardBuyersWhoPaidThem, tr.sellGuardNone),
            ]),
          ),
          FlowLabel(tr.sellGuardWhatCleerDoes),
          KitCard(
            child: Column(children: [
              GuardCheckRow(title: tr.sellGuardDo1Title, subtitle: tr.sellGuardDo1Body, tone: KitTone.info, icon: PhosphorIconsFill.numberCircleOne),
              GuardCheckRow(title: tr.sellGuardDo2Title, subtitle: tr.sellGuardDo2Body, tone: KitTone.info, icon: PhosphorIconsFill.numberCircleTwo),
              GuardCheckRow(title: tr.sellGuardDo3Title, subtitle: tr.sellGuardDo3Body, tone: KitTone.info, icon: PhosphorIconsFill.numberCircleThree),
            ]),
          ),
          const Gap(12),
          KitNote(text: tr.sellGuardNothingToDo),
        ],
      );
}

/// Guard-8-Limits: how much one buyer can pay into a code, by the seller's trust score. From CleerRules.
class PayCodeLimitsScreen extends ConsumerWidget {
  const PayCodeLimitsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(storefrontEligibilityProvider).value;
    final mine = me == null ? null : payCodeBand(trust: me.trustScore, completed: me.completedCount);
    // New account first, then by score from high to low, then at risk: the design's order.
    const order = [PayCodeBand.newAccount, PayCodeBand.building, PayCodeBand.good, PayCodeBand.excellent, PayCodeBand.atRisk];
    String rule(PayCodeBandRule r) => [
          if (r.maxPerBuyer == 0) tr.sellLimitCantCreate else if (r.reviewAlways) tr.sellLimitEveryChecked,
          if (r.photoAlways) tr.sellLimitPhotoAlways else if (r.maxPerBuyer != 0) tr.sellLimitPhotoOver(naira(CleerRules.payCodePhotoAbove)),
        ].join(' ');
    return FlowPage(
      title: tr.sellGuardLimitsTitle,
      listenText: tr.sellGuardLimitsSub,
      secondaryLabel: tr.sellGuardMyScore,
      onSecondary: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ScoreHistoryScreen())),
      children: [
        FlowHeading(tr.sellGuardLimitsHeading, sub: tr.sellGuardLimitsSub),
        KitCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(children: [
            for (final b in order)
              Container(
                key: Key('limit-${b.name}'),
                decoration: BoxDecoration(color: b == mine ? AppColors.brandTint : null, borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(payCodeBandName(b) + (b == mine ? tr.sellLimitYou : ''), style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                      Text(rule(payCodeBandRule(b)), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                    ]),
                  ),
                  const Gap(10),
                  Text(payCodeLimitText(payCodeBandRule(b)), style: context.typo.titleSmall.copyWith(color: AppColors.secondary)),
                ]),
              ),
          ]),
        ),
        FlowLabel(tr.sellLimitAlways),
        KitCard(
          child: Column(children: [
            for (final t in [tr.sellLimitAlways1, tr.sellLimitAlways2, tr.sellLimitAlways3('${CleerRules.payCodeReportsToPause}'), tr.sellLimitAlways4])
              GuardCheckRow(title: t, subtitle: '', tone: KitTone.good, icon: PhosphorIconsFill.shieldCheck),
          ]),
        ),
      ],
    );
  }
}
