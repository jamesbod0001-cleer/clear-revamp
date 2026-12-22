import 'package:cleer/ui/core/widgets/dead_end.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_links/guest/guest_checkout_screens.dart' show GuestCheckoutScreen, guestPayAllowed;
import 'package:go_router/go_router.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show ensureWithinLimit;
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/trust/trust_screens.dart' show WhereMoneyIsScreen;
import 'package:cleer/ui/storefront/widgets/public_storefront_screen.dart' show ReportShopSheet;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer/domain/services/checkout_recovery.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/ui/payment_links/pay_code/buyer_guard_screens.dart';
import 'package:cleer_core/cleer_core.dart' show CleerRules, PayCodeState;

/// PUBLIC buyer checkout — /p/:handle/:slug (works on web + deep link, like AcceptAgreementRoute).
/// Fixed-price links go to payment. Open-amount links ask the seller to confirm first.
/// Buyers without an account are sent
/// to CreateAccountRoute(redirectTo: this location) first.
class PaymentLinkCheckoutScreen extends HookConsumerWidget {
  const PaymentLinkCheckoutScreen({super.key, required this.handle, required this.slug, this.channel});
  final String handle;
  final String slug;
  /// Where the buyer came from (`?c=video`), passed on with the order so the seller sees which share sells.
  final LinkChannel? channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(publicPaymentLinkProvider(handle, slug));
    final buyerAmt = useTextEditingController();
    final purpose = useTextEditingController();
    useListenable(buyerAmt);
    useListenable(purpose);
    final busy = useState(false);
    final attempt = useRef<({String id, double amount, String? purpose, String? month, String? quote, Map<String, dynamic>? when})?>(null);
    final qrOpen = useState(false);
    final profile = ref.watch(userProfileProvider);
    // Guard-4: for a pay code, the buyer first checks the seller's live photo and name before paying.
    final sellerChecked = useState(false);
    final fmt = NumberFormat('#,##0');

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.paymentLinkAppBarTitle(AppConfig.publicHost, handle, slug), style: context.typo.bodySmall), centerTitle: true),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        // A failed load (no signal, a server hiccup) is not a missing link: offer another try, not a scam warning.
        error: (e, _) => RequestFailureView(error: e, onRetry: () => ref.invalidate(publicPaymentLinkProvider(handle, slug))),
        data: (link) {
          if (link == null) return _LinkDeadEnd(message: tr.thisLinkIsnTAvailable);
          // A pay code that buyers reported, or that is still being checked, says so rather than looking dead.
          if (link.guardState == PayCodeState.paused) return PausedCodePage(link: link, embedded: true);
          if (link.guardState != null && link.guardState != PayCodeState.live && link.guardState != PayCodeState.rejected) {
            return NotOpenYetView(link: link);
          }
          // PayBtn-8: a product the seller paused reads "Out of stock"; a monthly retainer that was switched off is just closed.
          if (!link.active) return _LinkDeadEnd(message: link.monthlyRetainer ? tr.thisLinkIsNoLongerActive : tr.outOfStock);
          if (link.payCode != null && link.guardState == PayCodeState.live && !sellerChecked.value) {
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
              SellerCheckCard(
                link: link,
                onSame: () => sellerChecked.value = true,
                onDifferent: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NamesDontMatchScreen(link: link))),
              ),
            ]);
          }
          final openAmount = link.amount == null;
          final serviceMonth = DateTime.tryParse('${link.retainerMonth}-01');
          final purposeText = purpose.text.trim();
          final amount = link.amount ?? (double.tryParse(buyerAmt.text.replaceAll(',', '')) ?? 0);
          // The growth action enforces the same cap before creating an agreement.
          final overOpenLinkLimit = openAmount && amount > CleerRules.openLinkMaxAmount;
          final ok = amount.isFinite && amount >= 100 && !overOpenLinkLimit
              && (!openAmount || purposeText.length >= 4)
              && (!link.monthlyRetainer || serviceMonth != null);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
            if (link.seller != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.color.outline)),
                child: Row(children: [
                  CircleAvatar(backgroundColor: context.color.grayComponent, child: Text(link.seller!.name.characters.first)),
                  const Gap(12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [Flexible(child: Text(link.seller!.business ?? link.seller!.name, style: context.typo.titleSmall)), if (link.seller!.verified) ...[const Gap(4), PhosphorIcon(PhosphorIconsFill.sealCheck, size: 16, color: context.color.primary)]]),
                    Text('${link.seller!.rating != null ? '${tr.ratingStarsCount(link.seller!.rating!.toStringAsFixed(1), link.seller!.ratings)} · ' : ''}${link.seller!.completed} completed${link.seller!.trust != null ? tr.trust51794('${link.seller!.trust}') : ''}${link.seller!.verified ? tr.ninVerified58b98 : ''}', style: context.typo.bodySmall),
                  ])),
                ]),
              ),
              const Gap(12),
            ],
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: context.color.outline)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.youRePayingFor, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                const Gap(4),
                Text(link.title, style: context.typo.titleLarge),
                if (serviceMonth != null) ...[
                  const Gap(6),
                  Text(tr.businessRetainerFor(DateFormat('MMMM yyyy').format(serviceMonth))),
                  Text(tr.businessRetainerBuyerHelp),
                ],
                const Gap(8),
                if (link.amount != null)
                  Text('₦${fmt.format(link.amount)}', style: context.typo.headlineMedium.copyWith(color: context.color.secondary))
                else ...[
                  TextField(
                    controller: buyerAmt,
                    enabled: !busy.value && attempt.value == null,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: context.typo.headlineSmall,
                    decoration: InputDecoration(
                      prefixText: '₦ ',
                      hintText: tr.enterAmount,
                      errorText: overOpenLinkLimit ? tr.businessOpenLinkLimit : null,
                      errorMaxLines: 3,
                    ),
                  ),
                  const Gap(12),
                  TextField(
                    controller: purpose,
                    enabled: !busy.value && attempt.value == null,
                    maxLength: 80,
                    decoration: InputDecoration(labelText: tr.businessPaymentPurpose),
                  ),
                  Text(tr.businessConfirmAmountInfo, style: context.typo.bodySmall),
                ],
              ]),
            ),
            if (ok && !openAmount && !link.monthlyRetainer) ...[
              const Gap(12),
              PaymentBreakdownCard(breakdown: PaymentBreakdown.of(item: amount.toDouble())),
            ],
            const Gap(16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.successLight, borderRadius: BorderRadius.circular(20), border: Border.all(color: context.color.green200)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
                Row(children: [
                  PhosphorIcon(PhosphorIconsFill.shieldCheck, color: context.color.green700, size: 18),
                  Gap(6),
                  Text(tr.howYouReProtected, style: context.typo.titleSmall),
                ]),
                for (final t in [
                  tr.t1YouPayIntoCleerEscrow,
                  if (link.monthlyRetainer)
                    tr.businessRetainerReleaseHelp
                  else ...[
                    tr.t2TheSellerShipsAndCan,
                    tr.t3CheckItWhenItArrives,
                  ],
                ])
                  Text(t, style: context.typo.bodySmall.copyWith(color: context.color.green850)),
              ]),
            ),
            const Gap(12),
            // Who holds the money while the deal is open: the same page as Profile → Where your money is.
            KitCard(
              key: const Key('checkout-who-holds'),
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const PhosphorIcon(PhosphorIconsFill.bank),
                title: Text(tr.ckxWhoHolds, style: context.typo.titleSmall),
                subtitle: Text(tr.ckxWhoHoldsSub, style: context.typo.bodySmall),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WhereMoneyIsScreen())),
              ),
            ),
            const Gap(12),
            Text(tr.businessBuyerPaymentSafety, style: context.typo.bodySmall),
            const Gap(20),
            FilledButton.icon(
              onPressed: (ok || attempt.value != null) && !busy.value && !profile.isLoading
                  ? () async {
                      if (busy.value) return;
                      final here = GoRouterState.of(context).uri.toString();
                      if (profile.value == null) {
                        if (guestPayAllowed(link)) {
                          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => GuestCheckoutScreen(link: link, channel: channel ?? LinkChannel.link)));
                        } else {
                          CreateAccountRoute(redirectTo: here).go(context);
                        }
                        return;
                      }
                      busy.value = true;
                      final owner = profile.value!.id;
                      const recovery = CheckoutRecovery();
                      try {
                        final nonce = await recovery.getOrCreate(owner, 'link', link.id);
                        final resumed = await runGrowth(ref.read(growthRepositoryProvider), 'resumeLinkCheckout', {'linkId': link.id, 'requestId': nonce});
                        if (!context.mounted) return;
                        if (resumed['id'] is String) {
                          await recovery.clear(owner, 'link', link.id);
                          if (context.mounted) AgreementDetailsRoute(id: resumed['id'] as String).go(context);
                          return;
                        }
                        if (attempt.value == null && !link.monthlyRetainer && !await ensureWithinLimit(context, ref, amount)) return;
                        if (!context.mounted) return;
                        // The link offers courier delivery: the buyer prices it to their address first, and the
                        // price goes on in the same step that makes the deal.
                        String? quoteToken;
                        Map<String, dynamic>? when;
                        if (attempt.value == null && link.deliveryEnabled && !openAmount) {
                          final me = ref.read(userProfileProvider).value;
                          final choice = await CustomBottomSheet.show<BuyDeliveryChoice>(
                            context: context,
                            // The buyer also says when they want it: kept with the courier price for the seller.
                            child: BuyDeliverySheet(linkId: link.id, itemTotal: amount.toDouble(), buyerName: me == null ? null : '${me.firstName} ${me.lastName}'.trim(), buyerPhone: me?.phoneNumber, askWhen: true),
                          );
                          if (choice == null || !context.mounted) return;
                          quoteToken = choice.quote?.quoteToken;
                          when = choice.quote == null ? null : choice.when;
                        }
                        final saved = attempt.value ??= (id: nonce, amount: amount, purpose: openAmount ? purposeText : null, month: link.retainerMonth, quote: quoteToken, when: when);
                        final id = await createAgreementFromLink(
                          ref.read(growthRepositoryProvider),
                          link.id,
                          saved.amount,
                          quoteToken: saved.quote,
                          purpose: saved.purpose,
                          retainerMonth: saved.month,
                          requestId: saved.id,
                          expectedAmount: openAmount ? null : saved.amount,
                          channel: channel,
                          deliveryWhen: saved.when,
                        );
                        await recovery.clear(owner, 'link', link.id);
                        if (context.mounted) AgreementDetailsRoute(id: id, action: openAmount || link.monthlyRetainer ? null : 'pay').go(context);
                      } catch (e) {
                        if (context.mounted && ['RETAINER_MONTH_CHANGED', 'QUOTE_EXPIRED', 'PRICE_CHANGED', 'COURIER_NOT_OFFERED'].contains(failureCode(e))) {
                          attempt.value = null;
                          await recovery.clear(owner, 'link', link.id);
                          ref.invalidate(publicPaymentLinkProvider(handle, slug));
                        }
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                      } finally {
                        if (context.mounted) busy.value = false;
                      }
                    }
                  : null,
              icon: PhosphorIcon(PhosphorIconsBold.lockSimple),
              label: Text(
                busy.value
                    ? (openAmount ? tr.businessSendingAmount : tr.businessPreparingCheckout)
                    : attempt.value != null
                    ? 'Resume checkout'
                    : guestPayAllowed(link) && !profile.isLoading && profile.value == null
                    ? tr.guestPayWithout
                    : link.monthlyRetainer
                    ? tr.businessOpenMonth
                    : openAmount
                    ? tr.businessSendAmount
                    : link.deliveryEnabled
                    ? 'Choose delivery & review'
                    : ok
                    ? tr.payIntoEscrow4ec35(fmt.format(PaymentBreakdown.of(item: amount.toDouble()).buyerTotal))
                    : tr.enterAnAmountToPay,
              ),
            ),
            const Gap(8),
            Center(child: Text(tr.businessCheckoutMethods, style: context.typo.bodySmall.copyWith(color: context.color.grey500))),
            // Pay on another phone: the same checkout as a QR code, for a buyer looking at it on a laptop or a friend's phone.
            if (link.amount != null && !link.monthlyRetainer) ...[
              const Gap(12),
              KitCard(
                key: const Key('checkout-qr'),
                padding: EdgeInsets.zero,
                child: Column(children: [
                  ListTile(
                    leading: const PhosphorIcon(PhosphorIconsBold.qrCode),
                    title: Text(tr.ckxPayOtherPhone, style: context.typo.titleSmall),
                    trailing: Icon(qrOpen.value ? Icons.expand_less : Icons.expand_more),
                    onTap: () => qrOpen.value = !qrOpen.value,
                  ),
                  if (qrOpen.value)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Column(children: [
                        QrImageView(key: const Key('checkout-qr-code'), data: link.urlFrom(LinkChannel.qr), size: 160, eyeStyle: const QrEyeStyle(color: AppColors.secondary), dataModuleStyle: const QrDataModuleStyle(color: AppColors.secondary)),
                        const Gap(8),
                        Text(tr.ckxPayOtherPhoneSub, textAlign: TextAlign.center, style: context.typo.bodySmall),
                      ]),
                    ),
                ]),
              ),
            ],
            // Signed in: a seller asking to be paid another way is reported from here, through the page report.
            if (profile.value != null && link.seller != null) ...[
              const Gap(8),
              Center(
                child: TextButton.icon(
                  key: const Key('checkout-report-outside'),
                  icon: const PhosphorIcon(PhosphorIconsBold.flag, size: 16),
                  label: Text(tr.ckxReportOutside),
                  onPressed: () => CustomBottomSheet.show<void>(context: context, child: ReportShopSheet(handle: link.handle, slug: link.slug, initialReason: 'PAY_OUTSIDE')),
                ),
              ),
            ],
            // PayBtn-6: someone without a Cleer account can still pay a fixed-price link, once their number and BVN
            // are confirmed (switched on with CleerRules.guestPayOn).
            if (guestPayAllowed(link) && !profile.isLoading && profile.value == null) ...[
              const Gap(8),
              Center(
                child: TextButton(
                  key: const Key('guest-pay-entry'),
                  onPressed: () => CreateAccountRoute(redirectTo: GoRouterState.of(context).uri.toString()).go(context),
                  child: Text(tr.guestCreateAccount),
                ),
              ),
            ],
            if (link.monthlyRetainer && ref.watch(userProfileProvider).value != null) ...[
              const Gap(16),
              _RetainerReminderToggle(linkId: link.id),
            ],
          ]);
        },
      ),
    );
  }
}


final _retainerReminderProvider = FutureProvider.autoDispose.family<bool, String>((ref, linkId) async {
  final buyer = ref.watch(userProfileProvider).value;
  if (buyer == null) return false;
  final result = await runGrowth(ref.watch(growthRepositoryProvider), 'retainerReminderStatus', {'linkId': linkId});
  return result['enabled'] == true;
});

class _RetainerReminderToggle extends HookConsumerWidget {
  const _RetainerReminderToggle({required this.linkId});
  final String linkId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _retainerReminderProvider(linkId);
    final setting = ref.watch(provider);
    final saving = useState(false);
    return setting.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, _) => TextButton(
        onPressed: () => ref.invalidate(provider),
        child: Text(tr.businessRetryRetainerReminder),
      ),
      data: (enabled) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: enabled,
        title: Text(tr.businessRetainerReminder),
        subtitle: Text(tr.businessRetainerReminderHelp),
        onChanged: saving.value ? null : (value) async {
          if (saving.value) return;
          saving.value = true;
          try {
            await runGrowth(ref.read(growthRepositoryProvider),
              value ? 'startRetainerReminder' : 'stopRetainerReminder', {'linkId': linkId});
            if (context.mounted) ref.invalidate(provider);
          } catch (error) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(error))));
            }
          } finally {
            if (context.mounted) saving.value = false;
          }
        },
      ),
    );
  }
}

/// A link that cannot be paid still gives the visitor somewhere to go.
class _LinkDeadEnd extends StatelessWidget {
  const _LinkDeadEnd({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(message, textAlign: TextAlign.center, style: context.typo.titleMedium),
        const SizedBox(height: 18),
        DeadEndAction(label: tr.rtCheckSellerOrLink, filled: true, onPressed: () => const ScamCheckRoute().push(context)),
        const SizedBox(height: 6),
        const GoToCleerButton(),
      ]),
    ),
  );
}
