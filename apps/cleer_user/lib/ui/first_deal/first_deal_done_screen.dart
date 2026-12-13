import 'package:cleer/domain/policies/first_deal.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_counterparty_sheet.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_prompt.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/storefront/reorder/reorder_screen.dart';
import 'package:cleer/ui/trust/trust_band_ui.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/config/trust_bands.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// First-4-Done: what someone sees when their first deal is finished. Their real trust score, a way to rate the other
/// person, the invite reward as the rules have it ([CleerRules.referralReward], [CleerRules.referralFriendDiscount]),
/// and ordering again when the deal was a shop order that can be ordered today.
///
/// With [preview] it is opened from the guide before the deal is finished: the same page in the future tense, with
/// nothing to tap but the way back.

/// A first name, or "the buyer" / "the seller" when the deal has no name.
String _first(String? name, String fallback) => name == null || name.trim().isEmpty ? fallback : name.trim().split(' ').first;

/// Whether this is the person's first deal. Null while that is still being read; false in the preview, for someone
/// who is not on the deal, and when it can't be read.
bool? watchIsFirstDeal(WidgetRef ref, Agreement agreement) {
  if (ref.watch(guestModeProvider)) return false;
  final profile = ref.watch(userProfileProvider);
  final me = profile.value?.id;
  if (me == null) return profile.isLoading ? null : false;
  if (!(agreement.participants?.contains(me) ?? false)) return false;
  // The server's count of finished deals decides first; the lists are only read for someone who may be on their first.
  final eligibility = ref.watch(storefrontEligibilityProvider);
  final completed = eligibility.value?.completedCount;
  if (completed == null) return eligibility.hasError ? false : null;
  if (completed > 1) return false;
  final open = ref.watch(userOngoingAgreementsProvider);
  final finished = ref.watch(userCompletedAgreementsProvider);
  final openDeals = open.value, finishedDeals = finished.value?.items;
  if (openDeals == null || finishedDeals == null) return open.hasError || finished.hasError ? false : null;
  return isFirstDeal(agreement, completedCount: completed, open: openDeals, finished: finishedDeals);
}

class FirstDealDoneScreen extends ConsumerWidget {
  const FirstDealDoneScreen({super.key, required this.agreement, this.preview = false});
  final Agreement agreement;
  final bool preview;

  static Future<void> open(BuildContext context, Agreement agreement, {bool preview = false}) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => FirstDealDoneScreen(agreement: agreement, preview: preview)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = agreement;
    final id = a.id!;
    final me = ref.watch(userProfileProvider).value;
    final isBuyer = (a.senderId ?? a.sender?.id) == me?.id;
    final buyer = _first(a.senderName ?? a.sender?.firstName, tr.theBuyer);
    final seller = _first(a.recipientName ?? a.recipient?.firstName, tr.theSeller);
    final other = isBuyer ? seller : buyer;
    final amount = naira(a.amount);
    // The real score, or no number at all while it loads or if it can't be read.
    final score = preview ? null : ref.watch(storefrontEligibilityProvider).value?.trustScore;
    final rating = preview ? null : ref.watch(completedDealRatingProvider(id)).value;
    final canRate = rating?['available'] == true || rating?['editable'] == true;
    final reorder = !preview && isBuyer ? ref.watch(reorderInfoProvider(id)).value : null;
    final canReorder = reorder?['reorderable'] == true && reorder?['available'] == true;
    final reward = naira(CleerRules.referralReward), discount = naira(CleerRules.referralFriendDiscount);

    final rows = <(Key, IconData, String, String, VoidCallback?)>[
      if (preview || canRate)
        (
          const Key('done-rate'),
          PhosphorIconsDuotone.star,
          tr.doneRate(other),
          tr.doneRateSub,
          preview
              ? null
              : () => RateCounterpartySheet.show(
                    context,
                    agreement: a,
                    initialStars: rating?['ownStars'] as int? ?? 0,
                    initialTags: (rating?['ownTags'] as List?)?.cast<String>() ?? const [],
                  ),
        ),
      (const Key('done-invite'), PhosphorIconsDuotone.users, tr.doneInvite, tr.doneInviteSub(reward, discount), preview ? null : () => ReferralsRoute().push<void>(context)),
      // Ordering again exists for shop orders only, and only while the shop can take the order.
      if (isBuyer && (preview ? a.shopOrder : canReorder))
        (const Key('done-again'), PhosphorIconsDuotone.arrowsClockwise, tr.doneAgain(seller), tr.doneAgainSub, preview ? null : () => ReorderScreen.open(context, id)),
    ];

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 40, 18, 28),
                    children: [
                      Center(
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(20)),
                          child: const Center(child: PhosphorIcon(PhosphorIconsDuotone.confetti, size: 32, color: AppColors.success)),
                        ),
                      ),
                      const Gap(14),
                      Text(
                        preview ? tr.donePreviewTitle : tr.doneTitle,
                        key: const Key('done-title'),
                        textAlign: TextAlign.center,
                        style: context.typo.headlineSmall.copyWith(fontSize: 22, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.secondary),
                      ),
                      const Gap(8),
                      Text(
                        preview
                            ? (isBuyer ? tr.donePreviewBuyerBody(amount, seller) : tr.donePreviewSellerBody(buyer, amount))
                            : (isBuyer ? tr.doneBuyerBody(amount, seller) : tr.doneSellerBody(buyer, amount)),
                        key: const Key('done-body'),
                        textAlign: TextAlign.center,
                        style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.grey800),
                      ),
                      const Gap(18),
                      if (preview)
                        _ScoreCard(score: null, heading: tr.donePreviewScore)
                      else if (score != null)
                        _ScoreCard(score: score, heading: tr.doneScoreStarted),
                      if (preview || score != null) const Gap(18),
                      if (preview) ...[
                        Padding(
                          padding: const EdgeInsets.only(left: 2, bottom: 8),
                          child: Text(tr.donePreviewThen, style: context.typo.labelMedium.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.grey800)),
                        ),
                      ],
                      KitCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (final (i, (key, icon, title, subtitle, onTap)) in rows.indexed) ...[
                              if (i > 0) const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                              InkWell(
                                key: key,
                                onTap: onTap,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  child: Row(
                                    children: [
                                      KitIconBox(icon, fg: AppColors.secondary),
                                      const Gap(12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(title, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                                            Text(subtitle, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.35, fontWeight: FontWeight.w400, color: AppColors.grey600)),
                                          ],
                                        ),
                                      ),
                                      if (onTap != null) ...[const Gap(8), const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey600)],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                  child: KeyedSubtree(
                    key: const Key('done-primary'),
                    child: KitPrimaryButton(
                      label: preview ? tr.guideBackToDeal : tr.doneGoHome,
                      onPressed: preview ? () => Navigator.of(context).maybePop() : () => HomeRoute().go(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The trust score in its band's colour, as a ring with the number in it. With no [score] (the preview, before the
/// first deal is finished) it says only that the score starts here: never a stand-in number.
class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.score, required this.heading});
  final int? score;
  final String heading;

  @override
  Widget build(BuildContext context) {
    final value = score;
    final look = value == null ? null : trustBandLook(TrustBands.of(value));
    return KitCard(
      key: const Key('done-score'),
      child: Row(
        children: [
          if (value != null && look != null)
            Semantics(
              label: tr.xtraTrustPill('$value', look.label),
              child: SizedBox(
                width: 64,
                height: 64,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 58,
                      height: 58,
                      child: CircularProgressIndicator(value: value.clamp(0, 100) / 100, strokeWidth: 6, color: look.color, backgroundColor: AppColors.surfaceSoft),
                    ),
                    ExcludeSemantics(child: Text('$value', style: context.typo.titleMedium.copyWith(fontSize: 19, height: 1, fontWeight: FontWeight.w700, color: look.color))),
                  ],
                ),
              ),
            )
          else
            const KitIconBox(PhosphorIconsDuotone.shieldCheck, size: 48),
          const Gap(14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (value != null && look != null) ...[
                  Text(heading, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, fontWeight: FontWeight.w500, color: AppColors.grey600)),
                  Text(tr.doneScoreLine('$value', look.label), key: const Key('done-score-line'), style: context.typo.titleMedium.copyWith(fontSize: 18, height: 1.3, fontWeight: FontWeight.w600, color: look.color)),
                ] else
                  Text(heading, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                Text(tr.doneScoreSub, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.4, fontWeight: FontWeight.w400, color: AppColors.grey600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Remembers which deals already opened "First deal done" on this phone. Falls back to memory when the phone store
/// is unavailable.
class FirstDealDoneStore {
  FirstDealDoneStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  /// Remembers for this app session only (tests, or where the phone store is not wanted).
  FirstDealDoneStore.memory() : _storage = null;
  final FlutterSecureStorage? _storage;
  final _shown = <String>{};
  String _key(String id) => 'first_deal_done_$id';

  /// True the first time only: marks the deal as shown at the same time.
  Future<bool> claim(String agreementId) async {
    if (!_shown.add(agreementId)) return false;
    final storage = _storage;
    if (storage == null) return true;
    try {
      if (await storage.read(key: _key(agreementId)) != null) return false;
      await storage.write(key: _key(agreementId), value: '1');
    } catch (_) {/* memory only */}
    return true;
  }
}

final firstDealDoneStoreProvider = Provider<FirstDealDoneStore>((ref) => FirstDealDoneStore());

/// On a finished deal's page. For someone's first deal it opens "First deal done" once, and the rating card does not
/// also open by itself (the page has its own "Rate" row). For every other finished deal it is [otherwise], which is
/// the usual rating card.
class FirstDealDonePrompt extends ConsumerStatefulWidget {
  const FirstDealDonePrompt({super.key, required this.agreement, this.otherwise});
  final Agreement agreement;
  final Widget? otherwise;

  @override
  ConsumerState<FirstDealDonePrompt> createState() => _FirstDealDonePromptState();
}

class _FirstDealDonePromptState extends ConsumerState<FirstDealDonePrompt> {
  bool _asked = false;

  Future<void> _open() async {
    final a = widget.agreement;
    final id = a.id;
    if (id == null || !mounted) return;
    if (!await ref.read(firstDealDoneStoreProvider).claim(id) || !mounted) return;
    // The page offers rating itself, so the rating card should not open by itself over it later.
    await ref.read(ratePromptStoreProvider).claim(id);
    if (!mounted) return;
    await FirstDealDoneScreen.open(context, a);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.agreement.status != AgreementStatus.released) return widget.otherwise ?? const SizedBox.shrink();
    final first = watchIsFirstDeal(ref, widget.agreement);
    // Still reading: wait, so the rating card can't open a moment before "First deal done" does.
    if (first == null) return const SizedBox.shrink();
    if (!first) return widget.otherwise ?? const SizedBox.shrink();
    if (!_asked) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _open());
    }
    return const SizedBox.shrink();
  }
}
