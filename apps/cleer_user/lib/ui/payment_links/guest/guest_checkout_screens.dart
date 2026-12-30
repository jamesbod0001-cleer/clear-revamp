import 'dart:async';

import 'package:uuid/uuid.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest_pay/guest_pay_provider.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, failureCode;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/refuse_delivery_note.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_common.dart' show StoredPhoto;
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Whether this link can be paid without an account: the switch is on and the price is fixed (no amount the buyer
/// types, no monthly retainer). The server checks the same and more (shared/guest-deal.ts).
/// Where Flutterwave's page sends the guest back to: Cleer's public pay page (its host is on the server's list).
String guestReturnUrl() => '${AppConfig.publicBaseUrl}/pay';

bool guestPayAllowed(PaymentLink l) => CleerRules.guestPayOn && l.amount != null && !l.monthlyRetainer && l.active && PaymentBreakdown.of(item: l.amount!).buyerTotal <= CleerRules.guestPayPerDay;

enum _Step { form, code, bvn, delivery }

/// PayBtn-6-Checkout: one page to order and pay without an account. Number and address, then the texted code and the
/// BVN check (CBN Tier 1), then delivery (a rider price to that address, or collect it) and the total with the Cleer
/// fee, then Flutterwave's page.
class GuestCheckoutScreen extends HookConsumerWidget {
  const GuestCheckoutScreen({super.key, required this.link, this.channel = LinkChannel.link});
  final PaymentLink link;
  final LinkChannel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final step = useState(_Step.form);
    final busy = useState(false);
    final code = useTextEditingController();
    final bvn = useTextEditingController();
    useListenable(code);
    useListenable(bvn);
    final sentTo = useState('');
    final phone = useState<String?>(null);
    final place = useState<Map<String, dynamic>?>(null);
    final session = useState<String?>(null);
    final paySession = useState<({String session, String firstName, String number})?>(null);
    final riders = useState<List<GuestRider>>([]);
    final rider = useState<GuestRider?>(null);
    final selected = useState(!link.deliveryEnabled);
    final quoteFailed = useState(false);
    final attempt = useState<String?>(null);
    final pendingDeal = useState<({String id, String shortCode, double total, String feeBearer})?>(null);
    // The two areas the rider prices are for (states only), for "Delivery (Ikeja → Lekki)".
    final areas = useState<({String? from, String? to})>((from: null, to: null));
    final pendingCheckout = useState<({String page, String? track})?>(null);
    final breakdown = PaymentBreakdown.of(item: link.amount ?? 0, delivery: rider.value?.price ?? 0);
    final seller = [link.seller?.business, link.seller?.name].whereType<String>().where((n) => n.trim().isNotEmpty).firstOrNull?.trim() ?? tr.theSelleraebd8;
    final api = ref.read(guestPayApiProvider);
    void toast(String m) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));

    Future<void> run(Future<void> Function() f) async {
      if (busy.value) return;
      if (ref.read(guestModeProvider)) return toast(tr.sellBringGuestNoSend);
      busy.value = true;
      try {
        await f();
      } catch (e) {
        if (context.mounted) {
          if (pendingDeal.value == null && ['QUOTE_EXPIRED', 'PRICE_CHANGED', 'COURIER_NOT_OFFERED'].contains(failureCode(e))) { attempt.value = null; selected.value = !link.deliveryEnabled; rider.value = null; }
          toast(failureText(e));
        }
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> start() => run(() async {
          final p = form.currentState?.place;
          final number = p == null ? null : guestPhone('${p['phone']}');
          if (p == null || number == null) return toast(tr.guestWhereSub);
          place.value = p;
          phone.value = number;
          sentTo.value = await api.sendCode(number);
          step.value = _Step.code;
        });

    Future<void> confirmCode() => run(() async {
          session.value = await api.checkCode(phone.value!, code.text.trim());
          step.value = _Step.bvn;
        });

    Future<void> loadQuotes() async {
      quoteFailed.value = false;
      try {
        final q = await api.quoteWithAreas(paySession.value!.session, linkId: link.id, address: place.value!);
        riders.value = q.riders;
        areas.value = (from: q.from, to: q.to ?? place.value?['state'] as String?);
      } catch (_) {
        riders.value = [];
        quoteFailed.value = true;
      }
    }

    Future<void> confirmId() => run(() async {
          final ok = await api.confirmBvn(session.value!, bvn.text.trim());
          if (!context.mounted) return;
          bvn.clear();
          paySession.value = ok;
          step.value = _Step.delivery;
          if (link.deliveryEnabled) await loadQuotes();
        });

    Future<void> pay() => run(() async {
          final ok = paySession.value!;
          if (!selected.value) return;
          attempt.value ??= const Uuid().v4();
          final deal = pendingDeal.value ??= await api.createDeal(ok.session, linkId: link.id, address: place.value!, channel: channel.name, quoteToken: rider.value?.token, requestId: attempt.value, expectedAmount: link.amount);
          final started = pendingCheckout.value ??= await api.checkout(ok.session, agreementId: deal.id, redirectUrl: guestReturnUrl(), expectedTotal: deal.total);
          final opened = await launchUrl(Uri.parse(started.page), mode: LaunchMode.externalApplication);
          if (!context.mounted) return;
          toast(opened ? 'Finish paying on the payment page. Your order will update after Cleer confirms it.' : 'Couldn’t open the payment page. Try again.');
        });

    final (label, action) = switch (step.value) {
      _Step.form => (tr.guestContinue, start),
      _Step.code => (tr.guestContinue, code.text.trim().length == 6 ? confirmCode : null),
      _Step.bvn => (tr.guestContinue, bvn.text.trim().length == 11 ? confirmId : null),
      _Step.delivery => (attempt.value != null ? 'Resume payment' : tr.guestPay(naira(breakdown.buyerTotal)), selected.value && (pendingDeal.value != null || breakdown.buyerTotal <= CleerRules.guestPayPerDay) ? pay : null),
    };
    return FlowPage(
      title: tr.guestPayWithout,
      primaryKey: const Key('guest-primary'),
      primaryLabel: label,
      onPrimary: busy.value ? null : action,
      children: [
        // Prototype: who is asking for the money and for what, before anything else.
        Text(tr.guestSellerAsks(seller), key: const Key('guest-seller-asks'), style: context.typo.titleMedium.copyWith(color: AppColors.grey1000)),
        const Gap(8),
        KitCard(
          key: const Key('guest-item'),
          child: Row(children: [
            if (link.photos.firstOrNull case final photo?) ...[
              SizedBox(width: 56, child: StoredPhoto(photo, key: const Key('guest-item-photo'), height: 56)),
              const Gap(12),
            ],
            Expanded(child: Text(link.title, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
            Text(naira(link.amount ?? 0), style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
          ]),
        ),
        const Gap(14),
        if (pendingCheckout.value?.track case final String track)
          TextButton(onPressed: () => launchUrl(Uri.parse(track)), child: Text(tr.guestTrack)),
        if (step.value == _Step.form) ...[
          FlowLabel(tr.guestWhereTitle),
          Text(tr.guestWhereSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          const Gap(8),
          DeliveryAddressForm(key: form),
        ],
        if (step.value == _Step.code) ...[
          FlowLabel(tr.guestCodeTitle(sentTo.value)),
          TextField(
            key: const Key('guest-code'),
            controller: code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            autofillHints: const [AutofillHints.oneTimeCode],
          ),
          KitNote(text: tr.guestCodeNote, caution: true),
          TextButton(onPressed: busy.value ? null : () => run(() async { sentTo.value = await api.sendCode(phone.value!); code.clear(); }), child: Text(tr.guestCheckoutResendCode)),
          TextButton(onPressed: busy.value ? null : () { code.clear(); step.value = _Step.form; }, child: Text(tr.guestCheckoutChangePhoneOrAddress)),
        ],
        if (step.value == _Step.bvn) ...[
          FlowLabel(tr.guestBvnTitle),
          Text(tr.guestBvnSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          TextField(
            key: const Key('guest-bvn'),
            controller: bvn,
            keyboardType: TextInputType.number,
            maxLength: 11,
            obscureText: true,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
        ],
        if (step.value == _Step.delivery) ...[
          FlowLabel(tr.guestDeliveryTitle),
          for (final r in riders.value) ...[
            _Choice(key: Key('guest-rider-${r.token.hashCode}'), on: rider.value == r, title: r.etaHours == null ? r.name : tr.guestRiderEta(r.name, r.etaHours!), price: naira(r.price), onTap: () { if (attempt.value == null && !busy.value) { rider.value = r; selected.value = true; } }),
            const Gap(8),
          ],
          _Choice(key: const Key('guest-collect'), on: selected.value && rider.value == null, title: tr.guestCollect, price: naira(0), onTap: () { if (attempt.value == null && !busy.value) { rider.value = null; selected.value = true; } }),
          if (quoteFailed.value)
            TextButton(onPressed: busy.value || attempt.value != null ? null : () => run(loadQuotes), child: Text(tr.guestCheckoutDeliveryPricesUnavailableRetry)),
          if (link.deliveryEnabled && riders.value.isEmpty && !quoteFailed.value) ...[
            const Gap(6),
            Text(tr.guestNoRiders, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          ],
        ],
        const Gap(14),
        FlowRow(tr.guestItemPrice, naira(breakdown.item)),
        if (rider.value != null)
          FlowRow(areas.value.from != null && areas.value.to != null ? tr.guestDeliveryRoute(areas.value.from!, areas.value.to!) : tr.delivery, naira(breakdown.delivery)),
        FlowRow(pendingDeal.value?.feeBearer == 'SPLIT' ? tr.guestProtectionSplit : tr.guestProtection, naira(breakdown.buyerFee)),
        FlowRow(tr.guestYouPay, naira(pendingDeal.value?.total ?? breakdown.buyerTotal), strong: true),
        const Gap(10),
        _PriceLocked(onReport: () => const ScamCheckRoute().push(context)),
        const Gap(10),
        if (rider.value != null) ...[RefuseDeliveryNote(fee: breakdown.delivery), const Gap(10)],
        Text(tr.guestSellerPaidWhen(seller), key: const Key('guest-seller-paid-when'), style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
        const Gap(6),
        KitNote(text: tr.guestHeldNote),
        const Gap(6),
        Text(tr.guestLimitNote(naira(CleerRules.guestPayPerDay)), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      ],
    );
  }
}

/// PayBtn-7-Rest: paid, Cleer does the rest. The tracking link and code are in the guest's text.
class GuestPaidScreen extends StatelessWidget {
  const GuestPaidScreen({super.key, required this.amount, required this.sellerFirstName, required this.number, this.track});
  final double amount;
  final String sellerFirstName, number;
  /// The guest's own order page, the same link their texts carry.
  final String? track;

  @override
  Widget build(BuildContext context) {
    final seller = sellerFirstName.isEmpty ? tr.theSelleraebd8 : sellerFirstName;
    final steps = [
      (tr.guestNowPaid, tr.guestNowPaidSub, true),
      (tr.guestNowPacks(seller), tr.guestNowPacksSub, false),
      (tr.guestNowCheck, tr.guestNowCheckSub(seller), false),
    ];
    return FlowPage(
      title: tr.guestPaidTitle,
      primaryKey: const Key('guest-track'),
      primaryLabel: tr.guestTrack,
      onPrimary: track == null ? null : () => launchUrl(Uri.parse(track!)),
      secondaryLabel: tr.guestCreateAccount,
      onSecondary: () => CreateAccountRoute().go(context),
      children: [
        FlowHeading(tr.guestPaidTitle, sub: tr.guestPaidHeld(naira(amount), seller)),
        FlowLabel(tr.guestNowTitle),
        for (final (title, sub, done) in steps)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PhosphorIcon(done ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle, size: 20, color: done ? AppColors.success : AppColors.grey600),
              const Gap(10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                ]),
              ),
            ]),
          ),
        KitCard(
          key: const Key('guest-texted'),
          color: AppColors.brandTint,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.guestTexted(number), style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            Text(tr.guestTextedSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
          ]),
        ),
        const Gap(10),
        Text(tr.guestAccountOffer, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      ],
    );
  }
}

/// How many times the order page asks for a waiting payment to be checked: every 15 seconds for five minutes.
const _guestPaymentChecks = 20;

/// The guest's own order page (/o/<code>?k=<key>, the link in their texts): where it is, and "This wasn't me".
class GuestOrderScreen extends HookConsumerWidget {
  const GuestOrderScreen({super.key, required this.shortCode, required this.trackKey});
  final String shortCode, trackKey;

  static String stepLabel(String step) => switch (step) {
        'WAITING_PAYMENT' => tr.guestStepWaiting,
        'SENT' => tr.guestStepSent,
        'DELIVERED' => tr.guestStepDelivered,
        'DONE' => tr.guestStepDone,
        'CANCELLED' => tr.guestStepCancelled,
        'PROBLEM' => tr.guestStepProblem,
        _ => tr.guestStepPaid,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(guestPayApiProvider);
    final reload = useState(0);
    final order = useFuture(useMemoized(() => api.track(shortCode, trackKey), [reload.value]));
    final stopped = useState(false);
    // The latest answer from asking the server to check the payment, newer than [order] while it waits.
    final checked = useState<Map<String, dynamic>?>(null);
    final waiting = !stopped.value && (checked.value ?? order.data)?['step'] == 'WAITING_PAYMENT';
    // Back from the card page with the payment not marked yet: Flutterwave's webhook marks it, and if it is lost the
    // server checks with Flutterwave when asked, so ask now and every 15 seconds for five minutes (as the app does for
    // a signed-in buyer). After that the server's regular checks still settle it.
    useEffect(() {
      if (!waiting) return null;
      var done = false, asks = 0;
      Timer? next;
      Future<void> ask() async {
        if (done) return;
        asks++;
        try {
          final r = await api.checkPayment(shortCode, trackKey);
          if (!done && context.mounted) checked.value = r;
        } catch (_) {
          // A check that fails is asked again; the webhook or the regular check still settles it.
        }
        if (!done && asks < _guestPaymentChecks) next = Timer(const Duration(seconds: 15), ask);
      }

      ask();
      return () {
        done = true;
        next?.cancel();
      };
    }, [waiting]);
    Future<void> notMe() async {
      final yes = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          content: Text(tr.guestNotMeConfirm),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(tr.cancel)),
            FilledButton(key: const Key('guest-not-me-yes'), onPressed: () => Navigator.of(d).pop(true), child: Text(tr.guestNotMe)),
          ],
        ),
      );
      if (yes != true) return;
      try {
        await api.notMe(shortCode, trackKey);
        stopped.value = true;
        checked.value = null;
        reload.value++;
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    final o = checked.value ?? order.data;
    return FlowPage(
      title: tr.guestOrderTitle,
      children: [
        if (order.hasError)
          KitNote(key: const Key('guest-order-bad'), text: tr.guestOrderLinkBad, caution: true)
        else if (o == null)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.brandDeep)))
        else ...[
          KitCard(
            key: const Key('guest-order'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${o['description'] ?? ''}', style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              Text(naira((o['amount'] as num?) ?? 0), style: context.typo.bodyMedium.copyWith(color: AppColors.grey800)),
              const Gap(8),
              Text(stepLabel('${o['step']}'), key: const Key('guest-order-step'), style: context.typo.titleSmall.copyWith(color: AppColors.secondary)),
              Text(tr.guestOrderNumber('${o['number'] ?? ''}'), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            ]),
          ),
          const Gap(14),
          if (stopped.value)
            KitNote(key: const Key('guest-not-me-done'), text: tr.guestNotMeDone)
          else if (o['step'] != 'CANCELLED') ...[
            Text(tr.guestNotMeSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('guest-not-me'),
                onPressed: notMe,
                icon: const PhosphorIcon(PhosphorIconsBold.warningOctagon, size: 16, color: AppColors.error),
                label: Text(tr.guestNotMe, style: const TextStyle(color: AppColors.error)),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// Prototype "Price locked when you pay": the price can't grow after paying, so any extra fee asked for later is a scam.
class _PriceLocked extends StatelessWidget {
  const _PriceLocked({required this.onReport});
  final VoidCallback onReport;
  @override
  Widget build(BuildContext context) => KitCard(
        key: const Key('guest-price-locked'),
        color: AppColors.brandTint,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 18, color: AppColors.secondary),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.guestPriceLockedTitle, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              const Gap(2),
              Text(tr.guestPriceLockedBody, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
              TextButton(
                key: const Key('guest-report'),
                onPressed: onReport,
                style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 36), alignment: Alignment.centerLeft),
                child: Text(tr.report, style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        ]),
      );
}

class _Choice extends StatelessWidget {
  const _Choice({super.key, required this.on, required this.title, required this.price, required this.onTap});
  final bool on;
  final String title, price;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => KitCard(
        borderColor: on ? AppColors.brandDeep : null,
        onTap: onTap,
        child: Row(children: [
          PhosphorIcon(on ? PhosphorIconsFill.radioButton : PhosphorIconsRegular.circle, size: 20, color: on ? AppColors.brandDeep : AppColors.grey600),
          const Gap(10),
          Expanded(child: Text(title, style: context.typo.labelLarge.copyWith(color: AppColors.grey1000))),
          Text(price, style: context.typo.labelLarge.copyWith(color: AppColors.grey1000)),
        ]),
      );
}
