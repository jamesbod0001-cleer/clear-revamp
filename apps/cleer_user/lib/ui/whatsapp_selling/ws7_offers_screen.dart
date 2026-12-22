import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/whatsapp_selling/ws11_routes.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_desk_data.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_desk_widgets.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// ws7 · Approvals: buyers' price offers Ava couldn't agree (below the seller's lowest price, or none set). The seller
/// accepts, counters or declines; the buyer is told on WhatsApp, as when the seller answers in the chat.
class WsOffersScreen extends ConsumerWidget {
  const WsOffersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(wsOffersProvider);
    return FlowPage(
      title: tr.ws7xOffersTitle,
      showLanguage: false,
      onBack: wsBack(context, wsMorePath),
      children: [
        KitNote(text: tr.ws7xOffersSub),
        const Gap(14),
        ...async.when(
          loading: () => [wsLoading()],
          error: (e, _) => [wsFailed(e, () => ref.invalidate(wsOffersProvider))],
          data: (offers) => offers.isEmpty
              ? [WsEmpty(icon: PhosphorIconsFill.sealCheck, title: tr.ws7xOffersEmpty, body: tr.ws7xOffersEmptySub)]
              : [for (final o in offers) _OfferCard(key: Key('ws7-offer-${o.ref}'), offer: o)],
        ),
      ],
    );
  }
}

class _OfferCard extends HookConsumerWidget {
  const _OfferCard({super.key, required this.offer});
  final WsOffer offer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final o = offer;
    final left = o.expiresAt?.difference(DateTime.now());

    Future<void> answer(String verb, {num? price}) async {
      busy.value = true;
      try {
        final r = await wsAnswerOffer(ref.read(growthRepositoryProvider), o.ref, verb, price: price);
        if (!context.mounted) return;
        wsSnack(context, switch (r.code) {
          'ACCEPTED' => tr.ws7xAccepted,
          'COUNTERED' => tr.ws7xCountered,
          'DECLINED' => tr.ws7xDeclined,
          'NOT_OPEN' => tr.ws7xNotOpen,
          'BAD_PRICE' => tr.ws7xBadPrice,
          _ => r.text.isEmpty ? tr.ws7xNotOpen : r.text,
        });
        ref.invalidate(wsOffersProvider);
      } catch (e) {
        if (context.mounted) wsFailure(context, e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> accept() async {
      final yes = await _confirm(context, tr.ws7xAcceptAsk(naira(o.price), o.title), tr.ws7xAcceptAskBody, tr.ws7xAccept(naira(o.price)));
      if (yes) await answer('accept');
    }

    Future<void> decline() async {
      final yes = await _confirm(context, tr.ws7xDeclineAsk, tr.ws7xDeclineAskBody, tr.ws7xDecline);
      if (yes) await answer('decline');
    }

    Future<void> counter() async {
      final price = await showDialog<num>(context: context, builder: (_) => _CounterDialog(offer: o));
      if (price != null) await answer('counter', price: price);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: KitCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const KitIconBox(PhosphorIconsBold.sealQuestion, bg: AppColors.amberTint, fg: AppColors.amberText, size: 36),
            const Gap(10),
            Expanded(child: Text(o.title, style: context.typo.labelMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.grey1000))),
          ]),
          const Gap(10),
          KitFacts(facts: [
            KitFact(tr.ws7xListedPrice, naira(o.listPrice)),
            KitFact(tr.ws7xLowestPrice, o.floor == null ? tr.ws7xLowestNotSet : naira(o.floor!)),
            KitFact(tr.ws7xBuyerOffered(o.buyer), naira(o.price), highlight: true),
            if (left != null && !left.isNegative) KitFact(tr.ws7xEndsIn, tr.ws7xEndsInValue(left.inHours, left.inMinutes % 60)),
          ]),
          const Gap(12),
          KitPrimaryButton(key: Key('ws7-accept-${o.ref}'), label: tr.ws7xAccept(naira(o.price)), busy: busy.value, onPressed: accept),
          const Gap(8),
          Row(children: [
            Expanded(
              child: OutlinedButton(key: Key('ws7-counter-${o.ref}'), onPressed: busy.value ? null : counter, child: Text(tr.ws7xCounter)),
            ),
            const Gap(8),
            Expanded(
              child: TextButton(
                key: Key('ws7-decline-${o.ref}'),
                style: TextButton.styleFrom(foregroundColor: AppColors.error),
                onPressed: busy.value ? null : decline,
                child: Text(tr.ws7xDecline),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

Future<bool> _confirm(BuildContext context, String title, String body, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr.ws7xCancel)),
          FilledButton(key: const Key('ws7-confirm'), onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// The seller's counter price: more than the buyer's offer, starting at their lowest price (or the listed price).
class _CounterDialog extends HookWidget {
  const _CounterDialog({required this.offer});
  final WsOffer offer;
  @override
  Widget build(BuildContext context) {
    final start = (offer.floor != null && offer.floor! > offer.price ? offer.floor! : offer.listPrice).round();
    final text = useTextEditingController(text: '$start');
    useListenable(text);
    final value = int.tryParse(text.text.replaceAll(',', ''));
    final ok = value != null && value > offer.price;
    return AlertDialog(
      title: Text(tr.ws7xCounterAsk(offer.title)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.ws7xCounterAskBody(naira(offer.price))),
        const Gap(12),
        TextField(
          key: const Key('ws7-counter-price'),
          controller: text,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
          decoration: InputDecoration(labelText: tr.ws7xCounterField, errorText: text.text.isEmpty || ok ? null : tr.ws7xBadPrice),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr.ws7xCancel)),
        FilledButton(key: const Key('ws7-counter-send'), onPressed: ok ? () => Navigator.pop<num>(context, value) : null, child: Text(tr.ws7xSend)),
      ],
    );
  }
}
