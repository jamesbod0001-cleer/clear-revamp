import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/service/service_deposit_screens.dart' show DepKindScreen;
import 'package:cleer/ui/service/service_staged_screens.dart' show SvcQuoteScreen;
import 'package:cleer/ui/trust/trust_more_screens.dart' show CleerNumbersScreen, GuaranteeScreen;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The screens that take someone from "what is Cleer?" to starting their first deal: how it works, the welcome,
/// what is covered, and "what are you doing?". They promise only what the app does today; every time limit comes
/// from [CleerRules], the same figures the server enforces.

Future<void> _open(BuildContext context, Widget screen) => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => screen));

/// A row that opens another page: an icon tile, a title, a line under it and a chevron.
class _LinkRow extends StatelessWidget {
  const _LinkRow({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              KitIconBox(icon, size: 38),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                    Text(subtitle, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.4, fontWeight: FontWeight.w400, color: AppColors.grey600)),
                  ],
                ),
              ),
              const Gap(8),
              const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey500),
            ],
          ),
        ),
      );
}

/// Buyer, Cleer in the middle, seller: where the money sits while a deal is open.
class _HoldStrip extends StatelessWidget {
  const _HoldStrip();

  @override
  Widget build(BuildContext context) {
    Widget party(IconData icon, String label, {bool middle = false}) => Expanded(
          child: Column(
            children: [
              KitIconBox(icon, size: 44, bg: middle ? AppColors.secondary : AppColors.brandTint, fg: middle ? AppColors.primary : AppColors.brandDeep),
              const Gap(6),
              Text(label, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            ],
          ),
        );
    const arrow = Padding(padding: EdgeInsets.only(bottom: 18), child: PhosphorIcon(PhosphorIconsBold.arrowRight, size: 16, color: AppColors.grey500));
    return KitCard(
      child: Column(
        children: [
          Row(
            children: [
              party(PhosphorIconsFill.user, tr.firstBuyer),
              arrow,
              party(PhosphorIconsFill.lockSimple, tr.firstCleerHolds, middle: true),
              arrow,
              party(PhosphorIconsFill.storefront, tr.firstSeller),
            ],
          ),
          const Gap(10),
          Text(tr.firstHoldCaption, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.45, color: AppColors.grey800)),
        ],
      ),
    );
  }
}

/// Home → How it works. The four steps every deal goes through, and where to read more.
class HowItWorksScreen extends StatelessWidget {
  const HowItWorksScreen({super.key});

  @override
  Widget build(BuildContext context) => FlowPage(
        title: tr.howItWorks,
        primaryKey: const Key('how-start-deal'),
        primaryLabel: tr.firstStartDeal,
        onPrimary: () => _open(context, const StartDealScreen()),
        children: [
          const _HoldStrip(),
          const Gap(12),
          KitSteps(
            heading: tr.firstFourSteps,
            stepKeyPrefix: 'how-step',
            steps: [
              (tr.firstHow1, tr.firstHow1Body),
              (tr.firstHow2, tr.firstHow2Body),
              (tr.firstHow3, tr.firstHow3Body),
              (tr.firstHow4, tr.firstHow4Body),
            ],
          ),
          const Gap(12),
          KitCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _LinkRow(key: const Key('how-guarantee'), icon: PhosphorIconsDuotone.shieldCheck, title: tr.trustGuarantee, subtitle: tr.profileGuaranteeSub, onTap: () => _open(context, const GuaranteeScreen())),
                const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                _LinkRow(key: const Key('how-money'), icon: PhosphorIconsDuotone.bank, title: tr.trustWhereMoneyIs, subtitle: tr.profileMoneySub, onTap: () => const WhereMoneyIsRoute().push(context)),
                const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                _LinkRow(key: const Key('how-fees'), icon: PhosphorIconsDuotone.receipt, title: tr.trustFeesDeadlines, subtitle: tr.firstFeesSub, onTap: () => const FeesDeadlinesRoute().push(context)),
                const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                _LinkRow(key: const Key('how-first-deal'), icon: PhosphorIconsDuotone.listChecks, title: tr.firstStepByStep, subtitle: tr.firstStepByStepSub, onTap: () => _open(context, const FirstDealWelcomeScreen())),
                const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
                _LinkRow(key: const Key('how-numbers'), icon: PhosphorIconsDuotone.chartBar, title: tr.trustNumbers, subtitle: tr.profileNumbersSub, onTap: () => _open(context, const CleerNumbersScreen())),
              ],
            ),
          ),
        ],
      );
}

/// On Home for someone with no deals yet: one tap to the guided first deal.
class FirstDealCard extends StatelessWidget {
  const FirstDealCard({super.key, this.firstName});
  final String? firstName;

  @override
  Widget build(BuildContext context) => KitCard(
        padding: EdgeInsets.zero,
        child: _LinkRow(
          key: const Key('home-first-deal'),
          icon: PhosphorIconsDuotone.listChecks,
          title: tr.firstStepByStep,
          subtitle: tr.firstStepByStepSub,
          onTap: () => _open(context, FirstDealWelcomeScreen(firstName: firstName)),
        ),
      );
}

/// "Let’s do your first deal together": the three things that will happen, and that the deal is covered.
class FirstDealWelcomeScreen extends StatelessWidget {
  const FirstDealWelcomeScreen({super.key, this.firstName});

  /// The person's first name when the app knows it; the heading greets them by it.
  final String? firstName;

  @override
  Widget build(BuildContext context) {
    final name = (firstName ?? '').trim();
    return FlowPage(
      title: tr.firstWelcomeBar,
      primaryKey: const Key('first-start'),
      primaryLabel: tr.firstStartMyFirst,
      onPrimary: () => _open(context, const StartDealScreen()),
      secondaryLabel: tr.firstLookAround,
      onSecondary: () => HomeRoute().go(context),
      children: [
        FlowHeading(name.isEmpty ? tr.firstWelcomeTitle : tr.firstWelcomeTitleNamed(name), sub: tr.firstWelcomeSub),
        KitSteps(
          heading: tr.firstWhatHappens,
          stepKeyPrefix: 'first-step',
          steps: [
            (tr.firstWelcome1, tr.firstWelcome1Body),
            (tr.firstWelcome2, tr.firstWelcome2Body),
            (tr.firstWelcome3, tr.firstWelcome3Body),
          ],
        ),
        const Gap(12),
        KitCard(
          padding: EdgeInsets.zero,
          child: _LinkRow(
            key: const Key('first-covered'),
            icon: PhosphorIconsDuotone.shieldCheck,
            title: tr.firstCoveredTitle,
            subtitle: tr.firstCoveredLine(CleerRules.disputeDecision.inHours),
            onTap: () => _open(context, const FirstDealCoveredScreen()),
          ),
        ),
      ],
    );
  }
}

/// "Your first deal is covered": what Cleer does today when a deal goes wrong, and what it cannot help with.
/// No special first-deal amount is promised; the general guarantee has its own page.
class FirstDealCoveredScreen extends StatelessWidget {
  const FirstDealCoveredScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget line(String text, {required bool covered}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhosphorIcon(covered ? PhosphorIconsFill.checkCircle : PhosphorIconsFill.xCircle, size: 18, color: covered ? AppColors.green700 : AppColors.grey500),
              const Gap(10),
              Expanded(child: Text(text, style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.45, color: AppColors.grey1000))),
            ],
          ),
        );
    final decide = CleerRules.disputeDecision.inHours, reply = CleerRules.disputeResponse.inHours;
    return FlowPage(
      title: tr.firstCoveredTitle,
      primaryKey: const Key('covered-start'),
      primaryLabel: tr.firstStartMyFirst,
      onPrimary: () => _open(context, const StartDealScreen()),
      children: [
        FlowHeading(tr.firstCoveredHead(decide)),
        KitCard(
          key: const Key('covered-yes'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FlowLabel(tr.firstCovered),
              line(tr.firstCovered1, covered: true),
              line(tr.firstCovered2, covered: true),
              line(tr.firstCovered3, covered: true),
            ],
          ),
        ),
        const Gap(12),
        KitCard(
          key: const Key('covered-no'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FlowLabel(tr.firstNotCovered),
              line(tr.firstNotCovered1, covered: false),
              line(tr.firstNotCovered2, covered: false),
              line(tr.firstNotCovered3, covered: false),
            ],
          ),
        ),
        const Gap(12),
        KitSteps(
          heading: tr.firstIfWrong,
          stepKeyPrefix: 'covered-step',
          steps: [
            (tr.firstWrong1, tr.firstWrong1Body),
            (tr.firstWrong2, tr.firstWrong2Body),
            (tr.firstWrong3(decide), tr.firstWrong3Body(reply)),
          ],
        ),
        const Gap(12),
        KitCard(
          padding: EdgeInsets.zero,
          child: _LinkRow(key: const Key('covered-guarantee'), icon: PhosphorIconsDuotone.shieldCheck, title: tr.trustGuarantee, subtitle: tr.profileGuaranteeSub, onTap: () => _open(context, const GuaranteeScreen())),
        ),
      ],
    );
  }
}

/// "What are you doing?" Each choice opens the set-up that gives that kind of deal the right protection.
class StartDealScreen extends ConsumerWidget {
  const StartDealScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Starting a deal needs an account; someone looking around is asked to sign up first.
    void start(VoidCallback go) => guestGuard(context, ref, go);
    final kinds = <(String, IconData, String, String, VoidCallback)>[
      ('item', PhosphorIconsDuotone.package, tr.firstKindItem, tr.firstKindItemSub, () => _BuyOrSellSheet.show(context)),
      ('service', PhosphorIconsDuotone.scissors, tr.firstKindService, tr.firstKindServiceSub,
        () => _open(context, const DepKindScreen(kinds: [OrderKind.hair, OrderKind.makeup, OrderKind.photoVideo, OrderKind.entertainment, OrderKind.other]))),
      ('made', PhosphorIconsDuotone.cake, tr.firstKindMade, tr.firstKindMadeSub,
        () => _open(context, const DepKindScreen(kinds: [OrderKind.cake, OrderKind.asoEbi, OrderKind.rentals, OrderKind.other]))),
      ('event', PhosphorIconsDuotone.confetti, tr.firstKindEvent, tr.firstKindEventSub, () => _open(context, const SvcQuoteScreen(kind: OrderKind.owambeFood))),
      ('stages', PhosphorIconsDuotone.listChecks, tr.firstKindStages, tr.firstKindStagesSub, () => _open(context, const SvcQuoteScreen())),
      ('abroad', PhosphorIconsDuotone.airplaneTilt, tr.firstKindAbroad, tr.firstKindAbroadSub, () => const AbroadBuyingRoute().push(context)),
      ('receiver', PhosphorIconsDuotone.usersThree, tr.firstKindReceiver, tr.firstKindReceiverSub, () => CreateAgreementRoute(type: AgreementType.send, abroad: true).push(context)),
    ];
    return FlowPage(
      title: tr.firstStartDeal,
      children: [
        FlowHeading(tr.firstKindTitle, sub: tr.firstKindSub),
        for (final (id, icon, title, subtitle, go) in kinds)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KitCard(
              padding: EdgeInsets.zero,
              child: _LinkRow(key: Key('kind-$id'), icon: icon, title: title, subtitle: subtitle, onTap: () => start(go)),
            ),
          ),
        const Gap(4),
        Center(
          child: TextButton(
            key: const Key('kind-ava'),
            onPressed: () => HelpSupportRoute().push(context),
            child: Text(tr.firstKindAva, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.brandDeep, fontWeight: FontWeight.w600)),
          ),
        ),
      ],
    );
  }
}

/// "Buying or selling an item": which side of the deal the person is on.
class _BuyOrSellSheet extends StatelessWidget {
  const _BuyOrSellSheet();

  static Future<void> show(BuildContext context) => CustomBottomSheet.show<void>(context: context, isDismissible: true, child: const _BuyOrSellSheet());

  @override
  Widget build(BuildContext context) {
    void go(AgreementType type) {
      Navigator.of(context).pop();
      CreateAgreementRoute(type: type).push(context);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr.firstKindItem, style: context.typo.titleLarge),
        const Gap(12),
        KitCard(
          padding: EdgeInsets.zero,
          child: _LinkRow(key: const Key('kind-item-buy'), icon: PhosphorIconsBold.arrowUpRight, title: tr.paySomeoneTitle, subtitle: tr.youReTheBuyer, onTap: () => go(AgreementType.send)),
        ),
        const Gap(8),
        KitCard(
          padding: EdgeInsets.zero,
          child: _LinkRow(key: const Key('kind-item-sell'), icon: PhosphorIconsBold.arrowDownLeft, title: tr.requestPaymentTitle, subtitle: tr.youReTheSeller, onTap: () => go(AgreementType.request)),
        ),
        const Gap(12),
      ],
    );
  }
}
