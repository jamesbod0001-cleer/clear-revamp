import 'dart:async';

import 'package:cleer/domain/providers/agreement/agreement_provider.dart' show homeDealSummaryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, myStorefrontProvider;
import 'package:cleer/domain/providers/whatsapp/whatsapp_link_provider.dart' show whatsAppStatusProvider;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer/ui/storefront/widgets/vendor_ai_screen.dart';
import 'package:cleer/ui/whatsapp/connect_whatsapp_screen.dart' show WhatsAppScreen;
import 'package:cleer/ui/whatsapp/sell/wa_shop_data.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

// Sell on WhatsApp, the seller's side (prototype v2 overlays ws0, ws1, ws4, ws5, ws6, ws13). Everything is read and
// written through storefront-action (waShop, waShopSet, setListingFloor, waSetStock, waTestAva, setStatus).

/// The own-number assistant needs the vendor assistant backend, which only some builds have.
const _vendorAi = bool.fromEnvironment('CLEER_VENDOR_AI', defaultValue: false);

void _push(BuildContext context, Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

/// Profile → Sell on WhatsApp. A live shop opens the seller home (ws0); otherwise the one-tap start (ws1).
class SellOnWhatsAppScreen extends ConsumerWidget {
  const SellOnWhatsAppScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(myStorefrontProvider);
    return store.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator(color: PC.brand))),
      error: (e, _) => PScreen(title: tr.ws1xTitle, children: [
        PNote(tone: PTone.red, body: failureText(e)),
        PBtn(tr.tryAgain, kind: PBtnKind.outline, expand: false, onTap: () => ref.invalidate(myStorefrontProvider)),
      ]),
      data: (s) => s != null && s.isLive ? const WaSellerHomeScreen() : const WaSellStartScreen(),
    );
  }
}

/// ws1: start in one tap.
class WaSellStartScreen extends ConsumerWidget {
  const WaSellStartScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(myStorefrontProvider).value;
    final current = store == null ? 0 : 1;
    Widget step(int n, String title, String sub) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          stageMarker(n, current),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: pt(15, w: w6)),
            Text(sub, style: pt(13, c: PC.slate, h: 1.4)),
          ])),
        ]);
    Future<void> start() async {
      if (store == null) {
        // Opening a shop has its own checks (ID, completed deals, payout bank): the shop page asks for what is missing.
        await StorefrontRoute().push<void>(context);
        if (context.mounted) ref.invalidate(myStorefrontProvider);
        return;
      }
      if (context.mounted) _push(context, const WaProductsCheckScreen());
    }

    return PScreen(
      title: tr.ws1xTitle,
      footer: [PBtn(store == null ? tr.ws1xStart : tr.ws1xContinue, key: const ValueKey('ws1x-start'), onTap: start)],
      children: [
        const Center(child: PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: 56, color: PC.green)),
        Text(tr.ws1xStartTitle, textAlign: TextAlign.center, style: pt(22, w: w7)),
        Text(tr.ws1xStartBody, textAlign: TextAlign.center, style: pt(14, c: PC.slate, h: 1.45)),
        step(0, tr.ws1xStep1, tr.ws1xStep1Sub),
        step(1, tr.ws1xStep2, tr.ws1xStep2Sub),
        step(2, tr.ws1xStep3, tr.ws1xStep3Sub),
        if (store == null) PNote(tone: PTone.blue, icon: PhosphorIconsBold.storefront, body: tr.ws1xNoShopNote),
        Text(tr.ws1xStartKeep, textAlign: TextAlign.center, style: pt(13, w: w6, c: PC.green)),
        if (_vendorAi && store != null)
          Center(child: TextButton(onPressed: () => _push(context, VendorAiScreen(store: store)), child: Text(tr.ws1xOwnNumber))),
      ],
    );
  }
}

/// ws4: "Are these right?" Each item with its number left and the seller's lowest price. [setup] while Ava is not on
/// yet: the footer turns Ava on and opens the share screen.
class WaProductsCheckScreen extends HookConsumerWidget {
  const WaProductsCheckScreen({super.key, this.setup = true});
  final bool setup;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(waShopProvider);
    final open = useState<String?>(null);
    final busy = useState(false);
    final floorText = useTextEditingController();

    Future<void> act(String action, Map<String, dynamic> payload, [String? ok]) async {
      if (busy.value) return;
      busy.value = true;
      try {
        await waShopAct(ref, action, payload);
        if (!context.mounted) return;
        ref.invalidate(waShopProvider);
        if (ok != null) say(context, ok);
      } on WaShopError catch (e) {
        if (context.mounted) say(context, e.message);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> turnOn(WaShopHome h) async {
      if (busy.value) return;
      busy.value = true;
      try {
        if (!h.live) await waShopAct(ref, 'setStatus', {'status': 'LIVE'});
        await waShopAct(ref, 'waShopSet', {'avaOn': true});
        if (!context.mounted) return;
        // Read again now: the page under this one turns into the seller home while the share screen is on top.
        waShopChanged(ref);
        say(context, tr.ws1xAvaOnToast);
        unawaited(Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const WaShareLinkScreen())));
      } on WaShopError catch (e) {
        if (context.mounted) say(context, e.message);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final h = home.value;
    final items = h?.items ?? const <WaShopItem>[];
    return PScreen(
      title: tr.ws1xCheckTitle,
      footer: h == null
          ? null
          : [
              setup
                  ? PBtn(tr.ws1xTurnOn, key: const ValueKey('ws1x-turn-on'), spin: busy.value, kind: items.isEmpty ? PBtnKind.greyMuted : PBtnKind.mint, onTap: items.isEmpty || busy.value ? null : () => turnOn(h))
                  : PBtn(tr.ws1xDone, onTap: () => Navigator.of(context).maybePop()),
            ],
      children: [
        Text(tr.ws1xCheckBody, style: pt(14, c: PC.slate, h: 1.45)),
        if (home.isLoading && h == null) const Center(child: CircularProgressIndicator(color: PC.brand)),
        if (home.hasError && h == null) PNote(tone: PTone.red, body: failureText(home.error!)),
        if (h != null && items.isEmpty) PNote(tone: PTone.amber, icon: PhosphorIconsBold.package, body: tr.ws1xNoItems),
        for (final i in items) ...[
          PBox(
            key: ValueKey('ws1x-item-${i.id}'),
            onTap: () {
              open.value = open.value == i.id ? null : i.id;
              floorText.text = i.floor == null ? '' : i.floor!.round().toString();
            },
            child: Row(children: [
              const PhosphorIcon(PhosphorIconsRegular.tag, size: 22, color: PC.navy),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.ws1xItemTitle(i.title, naira(i.price)), style: pt(15, w: w6)),
                Text(
                  '${i.stock == null ? tr.ws1xStockUncounted : tr.ws1xStockLeft(i.stock!)} · ${i.floor == null ? tr.ws1xNoFloor : tr.ws1xFloorLine(naira(i.floor!))}',
                  style: pt(13, c: i.floor == null ? PC.amberInk : PC.slate, h: 1.4),
                ),
              ])),
              Text(open.value == i.id ? tr.ws1xDone : tr.ws1xEdit, style: pt(13, w: w6, c: open.value == i.id ? PC.green : PC.blue)),
            ]),
          ),
          if (open.value == i.id)
            PBox(
              key: ValueKey('ws1x-editor-${i.id}'),
              color: PC.soft,
              border: PC.soft,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (i.stock != null)
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    PPill(tr.ws1xStockMinus, selected: false, onTap: i.stock! <= 0 ? () {} : () => act('waSetStock', {'listingId': i.id, 'stock': i.stock! - 1, 'expectedStock': i.stock})),
                    PPill(tr.ws1xStockPlus, selected: false, onTap: () => act('waSetStock', {'listingId': i.id, 'stock': i.stock! + 1, 'expectedStock': i.stock})),
                  ]),
                const SizedBox(height: 12),
                TextField(
                  key: ValueKey('ws1x-floor-${i.id}'),
                  controller: floorText,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                  decoration: InputDecoration(labelText: tr.ws1xFloorLabel, helperText: tr.ws1xFloorHelp, helperMaxLines: 3, filled: true, fillColor: Colors.white),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  PBtn(tr.ws1xFloorSave, key: ValueKey('ws1x-floor-save-${i.id}'), height: 44, size: 14, onTap: () {
                    final v = int.tryParse(floorText.text.trim());
                    if (v == null) return say(context, tr.ws1xFloorEnter);
                    act('setListingFloor', {'listingId': i.id, 'floor': v}, tr.ws1xFloorSaved);
                  }),
                  if (i.floor != null) ...[
                    const SizedBox(width: 8),
                    PBtn(tr.ws1xFloorClear, height: 44, size: 14, kind: PBtnKind.grey, onTap: () => act('setListingFloor', {'listingId': i.id, 'floor': null}, tr.ws1xFloorSaved)),
                  ],
                ]),
                TextButton(onPressed: () => StorefrontRoute().push<void>(context), child: Text(tr.ws1xPriceInShop)),
              ]),
            ),
        ],
        if (h != null)
          _Row(icon: PhosphorIconsRegular.camera, title: tr.ws1xAddProduct, sub: tr.ws1xAddProductSub, onTap: () async {
            await StorefrontRoute().push<void>(context);
            if (context.mounted) ref.invalidate(waShopProvider);
          }),
      ],
    );
  }
}

/// A plain tappable row: icon, title, one line under it, an arrow.
class _Row extends StatelessWidget {
  const _Row({super.key, required this.icon, required this.title, this.sub, required this.onTap, this.end});
  final IconData icon;
  final String title;
  final String? sub;
  final VoidCallback onTap;
  final Widget? end;
  @override
  Widget build(BuildContext context) => PBox(
        onTap: onTap,
        child: Row(children: [
          PhosphorIcon(icon, size: 22, color: PC.navy),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: pt(15, w: w6)),
            if (sub != null && sub!.isNotEmpty) Text(sub!, style: pt(13, c: PC.slate, h: 1.4)),
          ])),
          end ?? const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: PC.slate),
        ]),
      );
}

/// ws13: the shop link to share, once Ava is on.
class WaShareLinkScreen extends ConsumerWidget {
  const WaShareLinkScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = ref.watch(waShopProvider).value;
    final wa = ref.watch(whatsAppStatusProvider).value;
    final linked = wa?['linked'] == true;
    final chat = h == null ? null : waShopChatLink(wa?['chatNumber'] as String?, h.name ?? '', h.handle ?? '');
    final link = h?.hasShop == true ? h!.url : null;
    final words = link == null ? '' : tr.ws1xShareText(h!.name ?? '', chat ?? link);
    return PScreen(
      title: tr.ws1xTitle,
      footer: [PBtn(tr.ws1xDone, key: const ValueKey('ws1x-share-done'), onTap: () => Navigator.of(context).maybePop())],
      children: [
        const Center(child: PhosphorIcon(PhosphorIconsFill.checkCircle, size: 56, color: PC.green)),
        Text(tr.ws1xShareTitle, textAlign: TextAlign.center, style: pt(22, w: w7)),
        Text(tr.ws1xShareBody, textAlign: TextAlign.center, style: pt(14, c: PC.slate, h: 1.45)),
        if (link == null) const Center(child: CircularProgressIndicator(color: PC.brand)),
        if (link != null) PNote(icon: PhosphorIconsBold.link, title: link.replaceFirst('https://', ''), body: tr.ws1xYourLink),
        if (chat != null) PNote(tone: PTone.blue, icon: PhosphorIconsBold.whatsappLogo, title: tr.ws1xChatLink, body: tr.ws1xChatLinkSub),
        if (link != null)
          Wrap(spacing: 8, runSpacing: 8, children: [
            PPill(tr.ws1xShareStatus, key: const ValueKey('ws1x-share-status'), selected: true, onTap: () => shareOnWhatsApp(context, words)),
            PPill(tr.ws1xCopyLink, key: const ValueKey('ws1x-copy'), selected: false, onTap: () async {
              await Clipboard.setData(ClipboardData(text: chat ?? link));
              if (context.mounted) say(context, tr.ws1xCopied);
            }),
            PPill(tr.ws1xShareMore, selected: false, onTap: () => shareText(context, words)),
          ]),
        PNote(tone: PTone.blue, title: tr.ws1xStayTitle, body: linked ? tr.ws1xStayLinked : tr.ws1xStayNotLinked),
        if (!linked) PBtn(tr.ws1xConnect, kind: PBtnKind.outline, expand: false, onTap: () => _push(context, const WhatsAppScreen())),
      ],
    );
  }
}

/// ws0: the seller home. One next thing to do, the money on its way, the share link and More.
class WaSellerHomeScreen extends ConsumerWidget {
  const WaSellerHomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(waShopProvider);
    final h = home.value;
    final coming = ref.watch(homeDealSummaryProvider).value?.comingToYou ?? 0;
    final chatNumber = ref.watch(whatsAppStatusProvider).value?['chatNumber'] as String?;
    void answer() {
      if (chatNumber != null && RegExp(r'^[1-9]\d{9,14}$').hasMatch(chatNumber)) {
        launchUrl(Uri.https('wa.me', '/$chatNumber'), mode: LaunchMode.externalApplication);
      }
    }

    final children = <Widget>[];
    if (h == null) {
      children.add(home.hasError
          ? PNote(tone: PTone.red, body: failureText(home.error!))
          : const Center(child: CircularProgressIndicator(color: PC.brand)));
    } else {
      final live = h.live;
      children.add(Text(
        !live ? tr.ws1xAvaOff : h.avaOn ? tr.ws1xAvaSelling : tr.ws1xAvaPaused,
        key: const ValueKey('ws1x-home-status'),
        style: pt(14, w: w6, c: live && h.avaOn ? PC.green : PC.amberInk),
      ));
      final offer = h.offer;
      if (!live) {
        children.add(PBtn(tr.ws1xStartSelling, expand: false, onTap: () => _push(context, const WaSellStartScreen())));
      } else if (h.toPackCount > 0 && h.toPack != null) {
        children.addAll([
          PNote(key: const ValueKey('ws1x-next-pack'), icon: PhosphorIconsBold.package, title: tr.ws1xPackTitle(h.toPackCount), body: tr.ws1xPackSub(h.toPack!.item)),
          PBtn(tr.ws1xPackNow, expand: false, onTap: () => AgreementDetailsRoute(id: h.toPack!.id).push<void>(context)),
          if (offer != null) PBtn(tr.ws1xAnswerOne, expand: false, kind: PBtnKind.outline, onTap: () => _offerSheet(context, offer, answer, chatNumber != null)),
        ]);
      } else if (offer != null) {
        children.addAll([
          PNote(
            key: const ValueKey('ws1x-next-offer'),
            tone: PTone.amber,
            icon: PhosphorIconsBold.sealQuestion,
            title: tr.ws1xOfferTitle,
            body: tr.ws1xOfferSub(naira(offer.price), offer.title, naira(offer.listPrice)),
          ),
          PBtn(tr.ws1xAnswerNow, key: const ValueKey('ws1x-answer'), expand: false, onTap: () => _offerSheet(context, offer, answer, chatNumber != null)),
        ]);
      } else {
        children.addAll([
          const Center(child: PhosphorIcon(PhosphorIconsFill.checkCircle, size: 44, color: PC.green)),
          Text(tr.ws1xNothing, key: const ValueKey('ws1x-next-none'), textAlign: TextAlign.center, style: pt(16, w: w6)),
          Text(tr.ws1xNothingSub, textAlign: TextAlign.center, style: pt(13, c: PC.slate, h: 1.4)),
        ]);
      }
      children.addAll([
        Text(tr.ws1xMoney, style: pt(13, w: w6, c: PC.slate)),
        PList(rows: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PKV(tr.ws1xComing, naira(coming), bold: true),
              const SizedBox(height: 4),
              Text(tr.ws1xComingSub, style: pt(12, c: PC.slate)),
            ]),
          ),
        ]),
        if (live) _Row(key: const ValueKey('ws1x-share-row'), icon: PhosphorIconsRegular.shareNetwork, title: tr.ws1xShareRow, sub: tr.ws1xShareRowSub, onTap: () => _push(context, const WaShareLinkScreen())),
        _Row(key: const ValueKey('ws1x-more'), icon: PhosphorIconsRegular.dotsThreeCircle, title: tr.ws1xMore, sub: tr.ws1xMoreSub, onTap: () => _push(context, const WaMoreScreen())),
      ]);
    }
    return PScreen(title: h?.name ?? tr.ws1xTitle, children: children);
  }

  void _offerSheet(BuildContext context, ({String ref, String title, double price, double listPrice}) offer, VoidCallback answer, bool canOpen) {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr.ws1xOfferTitle, style: pt(17, w: w7)),
            const SizedBox(height: 8),
            PKV(offer.title, naira(offer.listPrice)),
            const SizedBox(height: 4),
            PKV(tr.ws1xOfferBuyer, naira(offer.price), bold: true),
            const SizedBox(height: 12),
            Text(tr.ws1xOfferHow(offer.ref), style: pt(13, c: PC.slate, h: 1.45)),
            const SizedBox(height: 16),
            if (canOpen) Row(children: [PBtn(tr.ws1xOpenWhatsApp, icon: PhosphorIconsFill.whatsappLogo, onTap: answer)]),
          ]),
        ),
      ),
    );
  }
}

/// ws11, kept small: where everything else lives, including the WhatsApp connect page.
class WaMoreScreen extends ConsumerWidget {
  const WaMoreScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = ref.watch(waShopProvider).value;
    final store = ref.watch(myStorefrontProvider).value;
    final wa = ref.watch(whatsAppStatusProvider).value;
    return PScreen(title: tr.ws1xMore, children: [
      _Row(key: const ValueKey('ws1x-more-products'), icon: PhosphorIconsRegular.tag, title: tr.ws1xProducts, sub: h == null ? null : tr.ws1xProductsSub(h.items.length), onTap: () => _push(context, const WaProductsCheckScreen(setup: false))),
      _Row(key: const ValueKey('ws1x-more-settings'), icon: PhosphorIconsRegular.slidersHorizontal, title: tr.ws1xSettings, onTap: () => _push(context, const WaAvaSettingsScreen())),
      _Row(icon: PhosphorIconsRegular.chatCircleDots, title: tr.ws1xTry, sub: tr.ws1xTrySub, onTap: () => _push(context, const WaTestAvaScreen())),
      _Row(icon: PhosphorIconsRegular.storefront, title: tr.ws1xMyShop, sub: tr.ws1xMyShopSub, onTap: () => StorefrontRoute().push<void>(context)),
      _Row(
        key: const ValueKey('ws1x-more-whatsapp'),
        icon: PhosphorIconsRegular.whatsappLogo,
        title: tr.ws1xChannel,
        sub: wa?['linked'] == true ? tr.ws1xChannelLinked('${wa?['maskedNumber'] ?? ''}') : tr.ws1xChannelSub,
        onTap: () => _push(context, const WhatsAppScreen()),
      ),
      if (_vendorAi && store != null) _Row(icon: PhosphorIconsRegular.plugsConnected, title: tr.ws1xOwnLine, sub: tr.ws1xOwnLineSub, onTap: () => _push(context, VendorAiScreen(store: store))),
    ]);
  }
}

/// ws5: Ava settings. Three switches; More settings holds the biggest discount.
class WaAvaSettingsScreen extends HookConsumerWidget {
  const WaAvaSettingsScreen({super.key});
  static const discounts = [0, 5, 10, 15];
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(waShopProvider);
    final wa = ref.watch(whatsAppStatusProvider).value;
    final more = useState(false);
    final busy = useState(false);
    final h = home.value;
    Future<void> set(Map<String, dynamic> p) async {
      if (busy.value) return;
      busy.value = true;
      try {
        await waShopAct(ref, 'waShopSet', p);
        if (!context.mounted) return;
        ref.invalidate(waShopProvider);
        say(context, tr.ws1xSaved);
      } on WaShopError catch (e) {
        if (context.mounted) say(context, e.message);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Widget toggle(Key key, IconData icon, String title, String sub, bool on, VoidCallback onTap) => PBox(
          key: key,
          onTap: busy.value ? null : onTap,
          child: Row(children: [
            PhosphorIcon(icon, size: 22, color: PC.navy),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: pt(15, w: w6)),
              Text(sub, style: pt(13, c: PC.slate, h: 1.4)),
            ])),
            const SizedBox(width: 8),
            PToggle(on),
          ]),
        );

    final linked = wa?['linked'] == true;
    return PScreen(title: tr.ws1xSettings, children: [
      Text(tr.ws1xSetBody, style: pt(14, c: PC.slate, h: 1.45)),
      if (h == null)
        home.hasError ? PNote(tone: PTone.red, body: failureText(home.error!)) : const Center(child: CircularProgressIndicator(color: PC.brand))
      else ...[
        toggle(const ValueKey('ws1x-set-answers'), PhosphorIconsRegular.robot, tr.ws1xSetAnswers, h.avaOn ? tr.ws1xSetAnswersOn : tr.ws1xSetAnswersOff, h.avaOn,
            () => set({'avaOn': !h.avaOn})),
        toggle(const ValueKey('ws1x-set-bargain'), PhosphorIconsRegular.handshake, tr.ws1xSetBargain, tr.ws1xSetBargainSub, h.bargain, () => set({'bargain': !h.bargain})),
        // Alerts reach WhatsApp once the number is connected to Cleer; the connect page is where that changes.
        toggle(const ValueKey('ws1x-set-alerts'), PhosphorIconsRegular.whatsappLogo, tr.ws1xSetAlerts,
            linked ? tr.ws1xSetAlertsOn('${wa?['maskedNumber'] ?? ''}') : tr.ws1xSetAlertsOff, linked, () => _push(context, const WhatsAppScreen())),
        _Row(
          key: const ValueKey('ws1x-more-settings-toggle'),
          icon: more.value ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown,
          title: more.value ? tr.ws1xFewerSettings : tr.ws1xMoreSettings,
          sub: tr.ws1xMoreSettingsSub,
          end: const SizedBox.shrink(),
          onTap: () => more.value = !more.value,
        ),
        if (more.value) ...[
          Text(tr.ws1xMaxDiscount, style: pt(13, w: w5, c: PC.slate)),
          PPills(
            key: const ValueKey('ws1x-discounts'),
            labels: [for (final d in discounts) '$d%'],
            index: discounts.indexOf(h.maxDiscountPct),
            onPick: (i) => set({'maxDiscountPct': discounts[i]}),
          ),
          _Row(icon: PhosphorIconsRegular.chatCircleDots, title: tr.ws1xTry, sub: tr.ws1xTrySub, onTap: () => _push(context, const WaTestAvaScreen())),
        ],
      ],
      PNote(tone: PTone.blue, icon: PhosphorIconsBold.shieldCheck, title: tr.ws1xNever, body: tr.ws1xNeverSub),
    ]);
  }
}

/// ws6: the seller writes as a pretend buyer; Ava answers as she would in the Cleer chat. Nothing is sent to anyone.
class WaTestAvaScreen extends HookConsumerWidget {
  const WaTestAvaScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = ref.watch(waShopProvider).value;
    final msgs = useState<List<({bool me, String text})>>(const []);
    final note = useState<Map<String, dynamic>?>(null);
    final session = useRef<Map<String, dynamic>?>(null);
    final busy = useState(false);
    final input = useTextEditingController();
    final first = h?.items.isNotEmpty == true ? h!.items.first : null;

    Future<void> send(String text) async {
      final t = text.trim();
      if (t.isEmpty || busy.value) return;
      busy.value = true;
      msgs.value = [...msgs.value, (me: true, text: t)];
      input.clear();
      try {
        final r = await waShopAct(ref, 'waTestAva', {'text': t, 'session': ?session.value});
        session.value = r['session'] is Map ? Map<String, dynamic>.from(r['session'] as Map) : null;
        msgs.value = [...msgs.value, (me: false, text: '${r['reply'] ?? ''}')];
        if (r['note'] is Map) note.value = Map<String, dynamic>.from(r['note'] as Map);
      } on WaShopError catch (e) {
        if (context.mounted) say(context, e.message);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Widget bubble(bool me, String text) => Align(
          alignment: me ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 300),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: me ? PC.greenBg : PC.blueBg, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(me ? tr.ws1xTestYou : tr.ws1xTestAva, style: pt(11, w: w6, c: PC.slate)),
              const SizedBox(height: 2),
              Text(text, style: pt(14, h: 1.4)),
            ]),
          ),
        );

    final n = note.value;
    final floor = (n?['floor'] as num?)?.toDouble();
    final shown = session.value?['draft'] is Map && ((session.value!['draft'] as Map)['items'] as List?)?.isNotEmpty == true;
    final lowOffer = first == null ? null : ((first.price * 0.6) / 500).floor() * 500;
    return PScreen(
      title: tr.ws1xTestTitle,
      footer: [
        Expanded(
          child: TextField(
            key: const ValueKey('ws1x-test-input'),
            controller: input,
            maxLength: 200,
            decoration: InputDecoration(hintText: tr.ws1xTestHint, counterText: ''),
            onSubmitted: send,
          ),
        ),
        SizedBox(width: 96, child: PBtn(tr.ws1xTestSend, key: const ValueKey('ws1x-test-send'), expand: false, onTap: busy.value ? null : () => send(input.text))),
      ],
      children: [
        PNote(tone: PTone.grey, icon: PhosphorIconsBold.lockSimple, body: tr.ws1xTestBody),
        for (final m in msgs.value) bubble(m.me, m.text),
        if (first != null)
          Wrap(spacing: 8, runSpacing: 8, children: [
            PPill(tr.ws1xTestAsk(first.title), key: const ValueKey('ws1x-test-ask'), selected: false, onTap: () => send(tr.ws1xTestAsk(first.title))),
            if (shown && lowOffer != null && lowOffer > 0)
              PPill(tr.ws1xTestLowOffer(naira(lowOffer)), key: const ValueKey('ws1x-test-offer'), selected: false, onTap: () => send(tr.ws1xTestLowOffer(naira(lowOffer)))),
          ]),
        if (n?['kind'] == 'belowFloor' && floor != null)
          PNote(key: const ValueKey('ws1x-test-passed'), icon: PhosphorIconsBold.checkCircle, title: tr.ws1xTestPassed, body: tr.ws1xTestPassedSub(naira(floor))),
        if (n?['kind'] == 'atFloor' && floor != null) PNote(tone: PTone.blue, title: tr.ws1xTestAtFloor(naira(floor)), body: tr.ws1xTestAtFloorSub),
        if (n?['kind'] == 'noFloor') PNote(tone: PTone.amber, title: tr.ws1xTestNoFloor, body: tr.ws1xTestNoFloorSub),
      ],
    );
  }
}
