import 'package:cleer/domain/policies/payment_issue.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer_api/cleer_api.dart' show kycRepositoryProvider;
import 'package:cleer/domain/providers/payment/payment_issue_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/deal_money_strip.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart' show openPayIntoEscrow;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// "Thu 10 Dec, 4:00 PM": deadlines on the payment problem screens.
String paymentProblemTime(DateTime t) => DateFormat('EEE d MMM, h:mm a').format(t);

/// The heading and line a payment problem gets on the deal screen's banner, for the person looking.
(String title, String body) paymentIssueSummary(PaymentIssue issue, Agreement agreement) {
  final buyer = dealFirstNames(agreement).$1;
  return switch (issue.kind) {
    PaymentIssueKind.underpaid => issue.isBuyer
        ? (tr.buyIssueUnderTitle(naira(issue.difference)),
            issue.topUpOpen ? tr.buyIssueUnderBody(naira(issue.received), naira(issue.needed)) : tr.buyIssueUnderBodyRepay(naira(issue.received), naira(issue.needed)))
        : (tr.buyIssueUnderSellerTitle(buyer), tr.buyIssueUnderSellerBody),
    PaymentIssueKind.overpaid => (tr.buyIssueOverTitle(naira(issue.difference)), tr.buyIssueOverBody(naira(issue.received), naira(issue.needed))),
    PaymentIssueKind.nameCheck => issue.isBuyer
        ? (tr.buyIssueNameTitle, tr.buyIssueNameBodyNoPayer(naira(issue.received)))
        : (tr.buyIssueNameSellerTitle, tr.buyIssueNameSellerBody),
    PaymentIssueKind.reversed => issue.isBuyer
        ? (tr.buyIssueReversedBuyerTitle, tr.buyIssueReversedBuyerBody(naira(issue.received)))
        : (tr.buyIssueReversedTitle, tr.buyIssueReversedBody(naira(issue.received))),
  };
}

/// Opens the full screen for a payment problem.
void openPaymentIssue(BuildContext context, Agreement agreement, PaymentIssue issue) {
  final Widget screen = switch (issue.kind) {
    PaymentIssueKind.underpaid => UnderpaidScreen(agreement: agreement, issue: issue),
    PaymentIssueKind.overpaid => OverpaidScreen(agreement: agreement, issue: issue),
    PaymentIssueKind.nameCheck => PayerNameScreen(agreement: agreement, issue: issue),
    PaymentIssueKind.reversed => ReversedPaymentScreen(agreement: agreement, issue: issue),
  };
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
}

/// On the deal screen: a payment problem that still needs either person to know or do something. Nothing when the
/// deal has none. A seller is not shown the buyer's overpayment: it changes nothing for them.
class PaymentIssueBanner extends ConsumerWidget {
  const PaymentIssueBanner({super.key, required this.agreement});
  final Agreement agreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issue = ref.watch(paymentIssueProvider(agreement.id!)).value;
    if (issue == null || !issue.needsAttention || (!issue.isBuyer && issue.kind == PaymentIssueKind.overpaid)) return const SizedBox.shrink();
    final (title, body) = paymentIssueSummary(issue, agreement);
    final bad = issue.kind == PaymentIssueKind.reversed || issue.kind == PaymentIssueKind.underpaid;
    return KitBanner(
      key: const Key('payment-issue-banner'),
      title: title,
      text: body,
      tone: bad ? KitTone.bad : KitTone.warn,
      icon: PhosphorIconsFill.warningCircle,
      action: tr.buyIssueOpen,
      onAction: () => openPaymentIssue(context, agreement, issue),
    );
  }
}

/// The shared shape of the payment problem screens: the deal's code and the person's role, the heading, the money
/// strip, then whatever the problem needs.
class DealIssuePage extends StatelessWidget {
  const DealIssuePage({
    super.key,
    required this.agreement,
    required this.isBuyer,
    required this.heading,
    required this.body,
    required this.children,
    this.strip,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });
  final Agreement agreement;
  final bool isBuyer;
  final String heading, body;
  final (MoneyAt, String)? strip;
  final List<Widget> children;
  final String? primaryLabel, secondaryLabel;
  final VoidCallback? onPrimary, onSecondary;

  @override
  Widget build(BuildContext context) {
    final (buyer, seller) = dealFirstNames(agreement);
    final s = strip;
    return FlowPage(
      title: tr.buyDealCode(agreement.shortCode),
      listenText: '$heading. $body',
      primaryLabel: primaryLabel,
      onPrimary: onPrimary,
      primaryKey: const Key('issue-primary'),
      secondaryLabel: secondaryLabel,
      onSecondary: onSecondary,
      children: [
        Align(alignment: AlignmentDirectional.centerStart, child: RolePill(isBuyer: isBuyer)),
        const Gap(12),
        FlowHeading(heading, sub: body),
        if (s != null) ...[MoneyStrip(at: s.$1, line: s.$2, buyerName: buyer, sellerName: seller, isBuyer: isBuyer), const Gap(12)],
        ...children,
      ],
    );
  }
}

/// A numbered step under "What happens next".
class _Step extends StatelessWidget {
  const _Step(this.number, this.title, this.body);
  final int number;
  final String title, body;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
            child: Text('$number', style: context.typo.labelSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.secondary)),
          ),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              const Gap(2),
              Text(body, style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.grey800)),
            ]),
          ),
        ]),
      );
}

/// Steps under the "What happens next" label, in a card.
class PaymentSteps extends StatelessWidget {
  const PaymentSteps({super.key, required this.steps});
  final List<(String, String)> steps;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FlowLabel(tr.buyWhatNext),
        KitCard(child: Column(children: [for (var i = 0; i < steps.length; i++) _Step(i + 1, steps[i].$1, steps[i].$2)])),
      ]);
}

/// Edge-Pay-Under: the transfer was short. The deal isn't paid, and the buyer either tops up (where the backend allows
/// it) or pays the full total again while the short transfer goes back.
class UnderpaidScreen extends ConsumerWidget {
  const UnderpaidScreen({super.key, required this.agreement, required this.issue});
  final Agreement agreement;
  final PaymentIssue issue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (buyer, _) = dealFirstNames(agreement);
    final deadline = issue.deadline;
    final (heading, body) = paymentIssueSummary(issue, agreement);
    void pay() => guestGuard(context, ref, () => openPayIntoEscrow(context, agreement));
    return DealIssuePage(
      agreement: agreement,
      isBuyer: issue.isBuyer,
      heading: heading,
      body: body,
      strip: (MoneyAt.cleer, tr.buyLinePartHeld(naira(issue.received))),
      primaryLabel: issue.isBuyer ? (issue.topUpOpen ? tr.buyPayRemaining(naira(issue.difference)) : tr.buyPayFullTotal(naira(issue.needed))) : null,
      onPrimary: pay,
      secondaryLabel: issue.isBuyer ? (issue.topUpOpen ? tr.buyCancelRefund(naira(issue.received)) : tr.buyTalkToCleer) : tr.viewDeal,
      onSecondary: issue.isBuyer
          ? (issue.topUpOpen
              ? () => guestGuard(context, ref, () => Navigator.of(context).pop())
              : () => guestGuard(context, ref, () => HelpSupportRoute().push(context)))
          : () => Navigator.of(context).pop(),
      children: [
        KitCard(
          child: Column(children: [
            FlowRow(tr.buyTotalToPay, naira(issue.needed)),
            FlowRow(tr.buyReceived, naira(issue.received)),
            const Divider(height: 14, color: AppColors.border),
            FlowRow(tr.buyStillToPay, naira(issue.difference), strong: true),
          ]),
        ),
        const Gap(12),
        if (issue.isBuyer)
          KitNote(
            icon: PhosphorIconsFill.shieldCheck,
            text: issue.topUpOpen && deadline != null
                ? tr.buyUnderSafeTopUp(naira(issue.received), paymentProblemTime(deadline))
                : tr.buyUnderSafeRefund(naira(issue.received)),
          ),
        const Gap(12),
        MirrorBox(issue.isBuyer ? tr.buyMirror(dealFirstNames(agreement).$2, tr.buyUnderMirror(buyer)) : tr.buyMirror(buyer, tr.buyIssueUnderBody(naira(issue.received), naira(issue.needed)))),
      ],
    );
  }
}

/// Edge-Pay-Over: the deal is paid and the extra goes back to the buyer's bank.
class OverpaidScreen extends StatelessWidget {
  const OverpaidScreen({super.key, required this.agreement, required this.issue});
  final Agreement agreement;
  final PaymentIssue issue;

  @override
  Widget build(BuildContext context) {
    final (heading, body) = paymentIssueSummary(issue, agreement);
    return DealIssuePage(
      agreement: agreement,
      isBuyer: issue.isBuyer,
      heading: heading,
      body: body,
      strip: (MoneyAt.cleer, tr.buyLineHeldShort(naira(agreement.amount))),
      primaryLabel: tr.viewDeal,
      onPrimary: () => Navigator.of(context).pop(),
      children: [
        KitCard(
          child: Column(children: [
            FlowRow(tr.buyReceived, naira(issue.received)),
            FlowRow(tr.buyNeeded, naira(issue.needed)),
            const Divider(height: 14, color: AppColors.border),
            FlowRow(tr.buyGoingBack, naira(issue.difference), strong: true),
            FlowRow(tr.buyArrives, tr.buyWithinWorkingDays(issue.refundWorkingDays)),
          ]),
        ),
      ],
    );
  }
}

/// Edge-Pay-Name: the transfer came from an account in another name. The buyer says who sent it; an unknown sender's
/// money goes back to where it came from.
class PayerNameScreen extends HookConsumerWidget {
  const PayerNameScreen({super.key, required this.agreement, required this.issue});
  final Agreement agreement;
  final PaymentIssue issue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = useState<PayerAnswer?>(issue.answer);
    final busy = useState(false);
    final done = useState<PaymentIssue?>(issue.state == PaymentIssueState.open ? null : issue);
    final me = ref.watch(userProfileProvider).value;
    final myName = [me?.firstName, me?.lastName].where((x) => x != null && x.isNotEmpty).join(' ');
    final payer = issue.payerName;
    final (title, _) = paymentIssueSummary(issue, agreement);
    final body = !issue.isBuyer
        ? tr.buyIssueNameSellerBody
        : payer != null && myName.isNotEmpty
            ? tr.buyIssueNameBody(naira(issue.received), payer, myName)
            : tr.buyIssueNameBodyNoPayer(naira(issue.received));

    void answer(PayerAnswer a) => guestGuard(context, ref, () async {
          busy.value = true;
          try {
            done.value = await answerPayerName(ref, agreement.id!, a) ?? issue;
          } catch (e) {
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
          } finally {
            busy.value = false;
          }
        });

    final answered = done.value;
    final open = issue.isBuyer && answered == null;
    return DealIssuePage(
      agreement: agreement,
      isBuyer: issue.isBuyer,
      heading: title,
      body: body,
      strip: (MoneyAt.cleer, tr.buyLineNameCheck(naira(issue.received))),
      primaryLabel: open ? tr.buyConfirmContinue : tr.viewDeal,
      onPrimary: open
          ? (busy.value || choice.value == null || choice.value == PayerAnswer.unknown ? null : () => answer(choice.value!))
          : () => Navigator.of(context).pop(),
      secondaryLabel: open ? tr.buyRefundToSender : null,
      onSecondary: open && !busy.value ? () => answer(PayerAnswer.unknown) : null,
      children: [
        if (open) ...[
          for (final (a, label, icon) in [
            (PayerAnswer.family, tr.buyPayerFamily, PhosphorIconsDuotone.usersThree),
            (PayerAnswer.business, tr.buyPayerBusiness, PhosphorIconsDuotone.briefcase),
            (PayerAnswer.unknown, tr.buyPayerUnknown, PhosphorIconsDuotone.question),
          ]) ...[
            KitOptionTile(key: Key('payer-${a.name}'), icon: icon, title: label, selected: choice.value == a, onTap: () => choice.value = a),
            const Gap(8),
          ],
          KitNote(text: tr.buyPayerUnknownNote),
        ] else if (answered != null)
          KitBanner(
            tone: answered.state == PaymentIssueState.refunding ? KitTone.warn : KitTone.good,
            text: answered.state == PaymentIssueState.refunding ? tr.buyPayerRefunding : tr.buyPayerThanks,
          ),
        const Gap(12),
        if (issue.isBuyer) MirrorBox(tr.buyMirror(dealFirstNames(agreement).$2, tr.buyNameMirror)),
      ],
    );
  }
}

/// Edge-Pay-Reversed: the buyer's bank pulled a card payment back. The seller must not send; the buyer is asked to pay
/// again before the deadline.
class ReversedPaymentScreen extends ConsumerWidget {
  const ReversedPaymentScreen({super.key, required this.agreement, required this.issue});
  final Agreement agreement;
  final PaymentIssue issue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (buyer, seller) = dealFirstNames(agreement);
    final (heading, body) = paymentIssueSummary(issue, agreement);
    final deadline = issue.deadline;
    if (issue.isBuyer) {
      return DealIssuePage(
        agreement: agreement,
        isBuyer: true,
        heading: heading,
        body: body,
        strip: (MoneyAt.buyer, tr.buyLineRefunded),
        primaryLabel: tr.buyPayAgain,
        onPrimary: () => guestGuard(context, ref, () => openPayIntoEscrow(context, agreement)),
        secondaryLabel: tr.buyDidntAsk,
        onSecondary: () => guestGuard(context, ref, () => HelpSupportRoute().push(context)),
        children: [
          if (deadline != null) KitNote(icon: PhosphorIconsFill.clock, text: tr.buyRevStep1Body(paymentProblemTime(deadline))),
          const Gap(12),
          MirrorBox(tr.buyMirror(seller, tr.buyIssueReversedBody(naira(issue.received)))),
        ],
      );
    }
    return DealIssuePage(
      agreement: agreement,
      isBuyer: false,
      heading: heading,
      body: body,
      strip: (MoneyAt.buyer, tr.buyLineRefunded),
      primaryLabel: tr.buyRevNotSent,
      onPrimary: () {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.buyRevKeepIt)));
        Navigator.of(context).pop();
      },
      secondaryLabel: tr.buyRevAlreadySent,
      onSecondary: () => guestGuard(context, ref, () => HelpSupportRoute().push(context)),
      children: [
        PaymentSteps(steps: [
          (tr.buyRevStep1Title, deadline == null ? '' : tr.buyRevStep1Body(paymentProblemTime(deadline))),
          (tr.buyRevStep2Title, tr.buyRevStep2Body),
          (tr.buyRevStep3Title, tr.buyRevStep3Body),
        ]),
        const Gap(12),
        MirrorBox(tr.buyMirror(buyer, tr.buyRevMirror)),
      ],
    );
  }
}

/// Edge-Pay-Debited: the buyer's bank took the money but it hasn't reached Cleer. Opened from the payment screen's
/// slow-bank step, the USSD timeout and an unpaid deal. Nothing here moves money: "Check again" asks the provider,
/// and the receipt goes to support.
class DebitedScreen extends ConsumerWidget {
  const DebitedScreen({super.key, required this.agreement, this.sentAt, this.bank, this.reference, this.onCheckAgain});
  final Agreement agreement;
  /// When the payment was started, where known.
  final DateTime? sentAt;
  final String? bank, reference;
  /// Asks the payment provider again. Null where the screen was opened away from a payment: the deal is refreshed.
  final Future<void> Function()? onCheckAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (buyer, seller) = dealFirstNames(agreement);
    final total = agreement.breakdown.buyerTotal;
    final b = bank;
    final ref0 = reference;
    final sent = sentAt;
    return DealIssuePage(
      agreement: agreement,
      isBuyer: true,
      heading: tr.buyDebTitle,
      body: tr.buyDebBody(CleerRules.debitWatch.inHours),
      strip: (MoneyAt.buyer, tr.buyLineNothingHeld),
      primaryLabel: tr.payCheckAgain,
      onPrimary: () async {
        final check = onCheckAgain;
        if (check != null) {
          await check();
        } else {
          Navigator.of(context).pop();
        }
      },
      secondaryLabel: tr.buySendReceipt,
      onSecondary: () => guestGuard(context, ref, () => HelpSupportRoute().push(context)),
      children: [
        KitCard(
          child: Column(children: [
            FlowRow(tr.buyAmount, naira(total), strong: true),
            if (sent != null) FlowRow(tr.buySent, b == null ? paymentProblemTime(sent) : tr.buySentFrom(paymentProblemTime(sent), b)),
            if (ref0 != null) FlowRow(tr.buyCleerRef, ref0),
            if (sent != null) FlowRow(tr.buyKeepChecking, paymentProblemTime(sent.add(CleerRules.debitWatch))),
          ]),
        ),
        const Gap(12),
        PaymentSteps(steps: [
          (tr.buyDebStep1Title, tr.buyDebStep1Body),
          (tr.buyDebStep2Title, tr.buyDebStep2Body(seller)),
          (tr.buyDebStep3Title, tr.buyDebStep3Body),
        ]),
        const Gap(12),
        MirrorBox(tr.buyMirror(seller, tr.buyDebMirror(buyer))),
      ],
    );
  }
}

/// On an unpaid deal the buyer has to pay: the way in to Edge-Pay-Debited when the bank took money that hasn't shown.
class DebitedLink extends StatelessWidget {
  const DebitedLink({super.key, required this.agreement});
  final Agreement agreement;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: const Key('deal-debited'),
        icon: const Icon(PhosphorIconsRegular.bank, size: 18),
        label: Text(tr.buyDebitedLink),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DebitedScreen(agreement: agreement))),
      ),
    );
  }
}

/// Scam-Fake-Alert: for the seller while the deal isn't paid. A bank alert or screenshot proves nothing; only the deal
/// showing the money held does. With [agreementId], "Report a fake alert" puts the buyer in front of staff (once).
/// The board's "Remind the buyer to pay" is the waiting card's reminder on the same page, so it isn't repeated here.
class FakeAlertWarning extends HookConsumerWidget {
  const FakeAlertWarning({super.key, this.agreementId});
  final String? agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reported = useState(false), busy = useState(false);
    Future<void> report() async {
      if (busy.value || agreementId == null) return;
      busy.value = true;
      final r = await ref.read(kycRepositoryProvider).accountAction('reportChat', {'agreementId': agreementId, 'reason': 'FAKE_ALERT'});
      if (!context.mounted) return;
      busy.value = false;
      r.fold((_) => reported.value = true, (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))));
    }

    Widget row(IconData icon, Color color, String label, String text) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PhosphorIcon(icon, size: 16, color: color),
            const Gap(8),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '$label  ', style: context.typo.bodySmall.copyWith(fontWeight: FontWeight.w700, color: color)),
                TextSpan(text: text, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
              ])),
            ),
          ]),
        );
    return KitCard(
      key: const Key('fake-alert-warning'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.buyFakeAlertTitle, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const Gap(4),
        Text(tr.buyFakeAlertBody, style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.grey800)),
        row(PhosphorIconsFill.xCircle, AppColors.error, tr.buyFakeAlertNotProof, tr.buyFakeAlertNotProofBody),
        row(PhosphorIconsFill.checkCircle, AppColors.green700, tr.buyFakeAlertProof, tr.buyFakeAlertProofBody),
        if (agreementId != null) ...[
          const Gap(8),
          if (reported.value)
            Text(tr.buyFakeAlertReported, key: const Key('fake-alert-reported'), style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.green700))
          else
            TextButton.icon(
              key: const Key('fake-alert-report'),
              style: TextButton.styleFrom(foregroundColor: AppColors.error, padding: EdgeInsets.zero),
              onPressed: busy.value || ref.watch(guestModeProvider) ? null : report,
              icon: const PhosphorIcon(PhosphorIconsBold.flag, size: 16),
              label: Text(tr.buyFakeAlertReport),
            ),
        ],
      ]),
    );
  }
}
