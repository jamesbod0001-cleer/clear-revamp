import 'dart:async';
import 'dart:ui' as ui;

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/domain/providers/service/service_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/business/tools/biz_mode.dart';
import 'package:cleer/ui/business/tools/open_store_first.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/service/service_booking_screens.dart';
import 'package:cleer/ui/service/service_common.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

/// Starts service set-up: what work, then prices, then the shop poster. Real sellers need a shop first,
/// because prices are listings in it.
void openServiceSetup(BuildContext context) {
  final guest = ProviderScope.containerOf(context, listen: false).read(guestModeProvider);
  void go() => svcPush<void>(context, const SvcWorkScreen());
  guest ? go() : withStorefront(context, go);
}

IconData tradeIcon(ServiceTrade t) => switch (t) {
      ServiceTrade.barber => PhosphorIconsFill.scissors,
      ServiceTrade.hair => PhosphorIconsFill.sparkle,
      ServiceTrade.tailor => PhosphorIconsFill.needle,
      ServiceTrade.makeup => PhosphorIconsFill.paintBrush,
      ServiceTrade.mechanic => PhosphorIconsFill.wrench,
      ServiceTrade.other => PhosphorIconsFill.dotsThreeCircle,
    };

String tradeName(ServiceTrade t) => switch (t) {
      ServiceTrade.barber => tr.svcTradeBarber,
      ServiceTrade.hair => tr.svcTradeHair,
      ServiceTrade.tailor => tr.svcTradeTailor,
      ServiceTrade.makeup => tr.svcTradeMakeup,
      ServiceTrade.mechanic => tr.svcTradeMechanic,
      ServiceTrade.other => tr.svcTradeOther,
    };

/// Svc-1 · What work do you do? Tap a picture or just say it.
class SvcWorkScreen extends HookConsumerWidget {
  const SvcWorkScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(serviceTradeProvider);
    final picked = useState<ServiceTrade?>(saved);
    useEffect(() {
      if (picked.value == null && saved != null) picked.value = saved;
      return null;
    }, [saved]);
    final heard = useState<String?>(null);

    void next() {
      final t = picked.value;
      if (t == null) return;
      // Saved on the device in the background; the choice takes effect at once.
      unawaited(ref.read(serviceTradeProvider.notifier).choose(t));
      // A mechanic quotes jobs like a contractor; every other trade takes bookings.
      unawaited(ref.read(bizModeProvider.notifier).choose(t == ServiceTrade.mechanic ? BizMode.contractors : BizMode.services));
      svcPush<void>(context, const SvcPricesScreen());
    }

    return FlowPage(
      title: tr.svcWorkTitle,
      listenText: tr.svcWorkListen,
      primaryLabel: tr.svcNext,
      primaryKey: const Key('svc-work-next'),
      onPrimary: picked.value == null ? null : next,
      children: [
        FlowHeading(tr.svcWorkQuestion, sub: tr.svcWorkTapOne),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 0.95,
          children: [
            for (final t in ServiceTrade.values)
              _TradeTile(key: Key('svc-trade-${t.name}'), trade: t, selected: picked.value == t, onTap: () => picked.value = t),
          ],
        ),
        const Gap(18),
        FlowLabel(tr.svcJustSayIt),
        SvcVoiceButton(
          label: tr.svcSayYourWork,
          hint: tr.svcSayYourWorkHint,
          sample: (heard: SvcSamples.heardTrade, title: null, price: null),
          onHeard: (h) {
            final t = tradeFromSpeech(h.heard);
            heard.value = h.heard;
            if (t != null) picked.value = t;
          },
        ),
        if (heard.value != null) ...[
          const Gap(8),
          KitNote(
            icon: PhosphorIconsFill.ear,
            text: tradeFromSpeech(heard.value!) == null ? tr.svcHeardNoTrade(heard.value!) : tr.svcHeardTrade(heard.value!, tradeName(tradeFromSpeech(heard.value!)!)),
          ),
        ],
      ],
    );
  }
}

class _TradeTile extends StatelessWidget {
  const _TradeTile({super.key, required this.trade, required this.selected, required this.onTap});
  final ServiceTrade trade;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => KitCard(
        onTap: onTap,
        padding: const EdgeInsets.all(8),
        borderColor: selected ? AppColors.brandDeep : null,
        color: selected ? AppColors.brandTint : null,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          KitIconBox(tradeIcon(trade), size: 48),
          const Gap(8),
          Text(tradeName(trade), textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        ]),
      );
}

/// Svc-2 · Your prices. Say each service and its price; each one becomes a service in the seller's shop.
class SvcPricesScreen extends HookConsumerWidget {
  const SvcPricesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final prices = ref.watch(servicePricesProvider);
    // In preview, what the seller says is added here only.
    final added = useState<List<ServicePrice>>(const []);
    final saving = useState(false);

    Future<void> add(String title, double price) async {
      if (guest) {
        added.value = [...added.value, ServicePrice(id: 'new-${added.value.length}', title: title, price: price)];
        return;
      }
      saving.value = true;
      try {
        await addServicePrice(ref, title: title, price: price);
        if (context.mounted) svcSnack(context, tr.svcPriceAdded(title, naira(price)));
      } catch (e) {
        if (context.mounted) svcSnack(context, failureText(e));
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    Future<void> typeIt([SvcHeard? from]) async {
      final r = await showDialog<(String, double)>(context: context, builder: (_) => _PriceDialog(title: from?.title, price: from?.price));
      if (r != null) await add(r.$1, r.$2);
    }

    final list = [...?prices.value, ...added.value];
    return FlowPage(
      title: tr.svcPricesTitle,
      listenText: tr.svcPricesListen,
      primaryLabel: tr.svcDone,
      primaryKey: const Key('svc-prices-done'),
      onPrimary: () => svcPush<void>(context, const SvcPosterScreen()),
      children: [
        FlowHeading(tr.svcPricesQuestion, sub: tr.svcPricesSub),
        if (prices.isLoading && list.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (prices.hasError) KitBanner(tone: KitTone.bad, text: failureText(prices.error!)),
        for (final p in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KitCard(
              child: Row(children: [
                const KitIconBox(PhosphorIconsFill.tag, size: 36),
                const Gap(12),
                Expanded(child: Text(p.title, style: context.typo.bodyLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
                Text(naira(p.price), style: context.typo.bodyLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
              ]),
            ),
          ),
        if (!prices.isLoading && list.isEmpty) KitNote(text: tr.svcNoPricesYet),
        const Gap(8),
        if (saving.value) const LinearProgressIndicator(color: AppColors.brandDeep),
        SvcVoiceButton(
          label: tr.svcSayNextPrice,
          hint: tr.svcSayNextPriceHint,
          sample: SvcSamples.heardPrice,
          onHeard: (h) {
            final title = h.title, price = h.price;
            if (title != null && price != null && price >= CleerRules.listingMinPrice) {
              add(title, price);
            } else {
              // Something was missing: let them finish it by hand, with what was heard filled in.
              typeIt(h);
            }
          },
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('svc-price-type'),
            onPressed: saving.value ? null : () => typeIt(),
            icon: const PhosphorIcon(PhosphorIconsBold.keyboard, size: 16),
            label: Text(tr.svcTypeInstead),
          ),
        ),
        const Gap(4),
        KitNote(icon: PhosphorIconsFill.info, text: tr.svcPricesNote),
      ],
    );
  }
}

class _PriceDialog extends HookWidget {
  const _PriceDialog({this.title, this.price});
  final String? title;
  final double? price;

  @override
  Widget build(BuildContext context) {
    final name = useTextEditingController(text: title ?? '');
    final amount = useTextEditingController(text: price == null ? '' : price!.toStringAsFixed(0));
    final error = useState<String?>(null);
    return AlertDialog(
      title: Text(tr.svcAddPrice),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(key: const Key('svc-price-name'), controller: name, decoration: InputDecoration(labelText: tr.svcServiceName)),
        const Gap(8),
        TextField(
          key: const Key('svc-price-amount'),
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr.svcPriceNaira, errorText: error.value),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr.cancel)),
        TextButton(
          key: const Key('svc-price-save'),
          onPressed: () {
            final p = double.tryParse(amount.text.replaceAll(RegExp(r'[^0-9.]'), ''));
            if (name.text.trim().isEmpty || p == null || p < CleerRules.listingMinPrice) {
              error.value = tr.svcPriceInvalid(naira(CleerRules.listingMinPrice));
              return;
            }
            Navigator.pop(context, (name.text.trim(), p));
          },
          child: Text(tr.svcSave),
        ),
      ],
    );
  }
}

/// The shop details a poster or booking link needs.
typedef SvcShop = ({String name, String? city, String url, String handle});

final svcShopProvider = FutureProvider.autoDispose<SvcShop?>((ref) async {
  if (ref.watch(guestModeProvider)) return (name: SvcSamples.storeName, city: SvcSamples.storeCity, url: SvcSamples.storeUrl, handle: SvcSamples.storeHandle);
  final s = await ref.watch(myStorefrontProvider.future);
  return s == null ? null : (name: s.name, city: s.city, url: s.url, handle: s.handle);
});

String posterUrl(String url) {
  final u = Uri.parse(url);
  return u.replace(queryParameters: {...u.queryParameters, 'from': 'poster'}).toString();
}

/// Svc-3 · Your shop poster: a QR code customers scan to book and pay, to print or post to WhatsApp status.
class SvcPosterScreen extends HookConsumerWidget {
  const SvcPosterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(svcShopProvider);
    final posterKey = useMemoized(GlobalKey.new);
    final shared = useState(false);

    Future<void> shareToStatus(SvcShop s) async {
      final boundary = posterKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      try {
        final image = await boundary.toImage(pixelRatio: 3);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (data == null || !context.mounted) return;
        final r = await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(data.buffer.asUint8List(), mimeType: 'image/png')],
          fileNameOverrides: const ['cleer_poster.png'],
          text: tr.svcPosterShareText(s.name, posterUrl(s.url)),
        ));
        if (context.mounted) shared.value = r.status == ShareResultStatus.success;
      } catch (_) {
        if (context.mounted) svcSnack(context, tr.tryAgain);
      }
    }

    Future<void> printIt(SvcShop s) async {
      final doc = pw.Document(title: tr.svcPosterTitle, author: tr.cleer);
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (_) => pw.Center(
          child: pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
            pw.Text(tr.cleer, style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 24),
            pw.Text(s.city == null ? s.name : '${s.name} · ${s.city}', style: const pw.TextStyle(fontSize: 30)),
            pw.SizedBox(height: 24),
            pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: posterUrl(s.url), width: 300, height: 300),
            pw.SizedBox(height: 24),
            pw.Text(tr.svcScanToBook, style: pw.TextStyle(fontSize: 34, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 10),
            pw.Text(s.url.replaceFirst('https://', ''), style: const pw.TextStyle(fontSize: 18)),
          ]),
        ),
      ));
      try {
        final bytes = await doc.save();
        await Printing.layoutPdf(name: 'cleer_poster.pdf', onLayout: (_) async => bytes);
      } catch (_) {
        if (context.mounted) svcSnack(context, tr.tryAgain);
      }
    }

    final s = shop.value;
    return FlowPage(
      title: tr.svcPosterTitle,
      listenText: tr.svcPosterListen,
      primaryLabel: s == null ? null : tr.svcSendToStatus,
      primaryKey: const Key('svc-poster-status'),
      onPrimary: s == null ? null : () => shareToStatus(s),
      secondaryLabel: s == null ? null : tr.svcPrintPoster,
      onSecondary: s == null ? null : () => printIt(s),
      children: [
        if (shop.isLoading) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (shop.hasError) KitBanner(tone: KitTone.bad, text: failureText(shop.error!)),
        if (!shop.isLoading && !shop.hasError && s == null) KitBanner(tone: KitTone.warn, text: tr.svcOpenShopFirst),
        if (s != null) ...[
          RepaintBoundary(
            key: posterKey,
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.grey200)),
              child: Column(children: [
                Text(tr.cleer, style: context.typo.titleMedium.copyWith(fontWeight: FontWeight.w800, color: AppColors.brandDeep)),
                const Gap(10),
                Text(s.city == null ? s.name : '${s.name} · ${s.city}', textAlign: TextAlign.center, style: context.typo.titleLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
                const Gap(14),
                QrImageView(key: const Key('svc-poster-qr'), data: posterUrl(s.url), size: 200, padding: EdgeInsets.zero),
                const Gap(14),
                Text(tr.svcScanToBook, textAlign: TextAlign.center, style: context.typo.headlineSmall.copyWith(fontWeight: FontWeight.w800, color: AppColors.grey1000)),
                const Gap(4),
                Text(s.url.replaceFirst('https://', ''), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
              ]),
            ),
          ),
          const Gap(14),
          KitNote(icon: PhosphorIconsFill.printer, text: tr.svcPosterNote),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('svc-poster-see'),
              onPressed: () => ref.read(guestModeProvider)
                  ? svcPush<void>(context, const SvcBookPreviewScreen())
                  : PublicStorefrontRoute(handle: s.handle).push(context),
              icon: const PhosphorIcon(PhosphorIconsBold.eye, size: 16),
              label: Text(tr.svcSeeWhatCustomersSee),
            ),
          ),
          if (shared.value) ...[
            const Gap(10),
            KitBanner(tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, text: tr.svcPosterShared),
          ],
        ],
      ],
    );
  }
}

/// On the Business tools hub for service sellers: start set-up, or go back to prices and the poster.
class ServiceSetupCard extends ConsumerWidget {
  const ServiceSetupCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trade = ref.watch(serviceTradeProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: trade == null
          ? KitBanner(
              key: const Key('svc-setup-card'),
              icon: PhosphorIconsFill.microphone,
              title: tr.svcSetupCardTitle,
              text: tr.svcSetupCardText,
              action: tr.svcSetupCardStart,
              onAction: () => openServiceSetup(context),
            )
          : KitCard(
              key: const Key('svc-setup-card'),
              onTap: () {
                final guest = ref.read(guestModeProvider);
                void go() => svcPush<void>(context, const SvcPricesScreen());
                guest ? go() : withStorefront(context, go);
              },
              child: Row(children: [
                KitIconBox(tradeIcon(trade), size: 36),
                const Gap(12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tradeName(trade), style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                    Text(tr.svcSetupCardPrices, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                  ]),
                ),
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: AppColors.grey600),
              ]),
            ),
    );
  }
}
