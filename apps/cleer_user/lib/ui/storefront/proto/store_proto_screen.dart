// My storefront, laid out one for one from the prototype's Storefront screen and running on its sample shop
// ("Tunde's Gadgets"). The Grow tab is in store_proto_grow.dart.
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart' show pt, w6, w7, naira, say;
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/storefront/widgets/my_storefront_screen.dart' show MyStorefrontScreen, ListingEditorSheet, StoreDetailsSheet;
import 'package:cleer/ui/storefront/widgets/storefront_grow_tab.dart' show StoreGrowTab;
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show ProofThumbs;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer/ui/storefront/widgets/listing_questions.dart';
import 'package:cleer/ui/storefront/widgets/seller_card_screen.dart';
import 'package:cleer/ui/storefront/widgets/storefront_bundles.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/on_mint.dart';

part 'store_proto_grow.dart';
part 'store_proto_real.dart';

abstract final class SC {
  static const navy = AppColors.secondary, mint = AppColors.primary, ink = AppColors.grey1000, page = AppColors.surfaceMuted;
  static const line = AppColors.border, hair = AppColors.surfaceSoft, grey = AppColors.grey600, grey2 = AppColors.grey400, text = AppColors.grey800;
  static const seg = AppColors.cFFE9EBEF, chipLine = AppColors.outline, label = AppColors.grey500, soft = AppColors.grayComponent;
  static const green = AppColors.green700, greenDark = AppColors.success, greenBg = AppColors.successLight, greenLine = AppColors.green200, greenText = AppColors.green850;
  static const blueBg = AppColors.infoLight, blue = AppColors.blue700, blueInk = AppColors.blue800, sky = AppColors.primaryBlueLight;
  static const red = AppColors.error, redBg = AppColors.errorLight, redInk = AppColors.cFF5C0F11, redLine = AppColors.redBorder;
  static const amberBg = AppColors.amberTint, amber = AppColors.amberStrong, amberInk = AppColors.warning, brown = AppColors.amberText;
  static const star = AppColors.amberBright, wa = AppColors.whatsapp, greenInk = AppColors.green1000;
}

/// (title, price, shelf, icon, tile colour, icon colour, label, views, sold)
typedef _Product = (String, int, String, IconData, Color, Color, String, int, int);

const _products = <_Product>[
  ('iPhone 15 Pro Max · 256GB', 1150000, 'Phones', PhosphorIconsDuotone.deviceMobile, AppColors.infoLight, SC.navy, 'Best seller', 142, 9),
  ('Samsung Galaxy S24 Ultra', 980000, 'Phones', PhosphorIconsDuotone.deviceMobileCamera, AppColors.blue100, SC.navy, '', 88, 4),
  ('MacBook Air M2 · 13"', 1350000, 'Laptops', PhosphorIconsDuotone.laptop, AppColors.successLight, SC.greenDark, 'UK used', 64, 3),
  ('HP EliteBook 840 G8', 520000, 'Laptops', PhosphorIconsDuotone.laptop, AppColors.grayComponent, SC.text, '', 31, 2),
  ('AirPods Pro (2nd gen)', 185000, 'Accessories', PhosphorIconsDuotone.headphones, AppColors.amberTint, SC.brown, 'Only 2 left', 57, 6),
  ('20W fast charger + cable', 18500, 'Accessories', PhosphorIconsDuotone.plugCharging, AppColors.errorLight, SC.red, '', 23, 11),
];
const _viewing = [5, 0, 2, 0, 3, 1];
const _shelves = ['All', 'Phones', 'Laptops', 'Accessories'];

/// Short names used on the Grow tab: (name, price, icon, tile colour, icon colour, link slug).
const _grow = <(String, int, IconData, Color, Color, String)>[
  ('iPhone 15 Pro Max', 1150000, PhosphorIconsDuotone.deviceMobile, AppColors.infoLight, SC.navy, 'iphone15'),
  ('Galaxy S24 Ultra', 980000, PhosphorIconsDuotone.deviceMobileCamera, AppColors.blue100, SC.navy, 's24'),
  ('MacBook Air M2', 1350000, PhosphorIconsDuotone.laptop, AppColors.successLight, SC.greenDark, 'mba-m2'),
  ('HP EliteBook 840', 520000, PhosphorIconsDuotone.laptop, AppColors.grayComponent, SC.text, 'elitebook'),
  ('AirPods Pro 2', 185000, PhosphorIconsDuotone.headphones, AppColors.amberTint, SC.brown, 'airpods'),
  ('20W charger + cable', 18500, PhosphorIconsDuotone.plugCharging, AppColors.errorLight, SC.red, 'charger'),
];

class StoreProtoScreen extends ConsumerStatefulWidget {
  const StoreProtoScreen({super.key, this.buyerView = false});
  final bool buyerView;
  @override
  ConsumerState<StoreProtoScreen> createState() => StoreProtoState();
}

class StoreProtoState extends ConsumerState<StoreProtoScreen> {
  late bool owner = !widget.buyerView;
  String demo = 'eligible'; // eligible | new | paused
  String tab = 'shop';
  String shelf = 'All';
  final query = TextEditingController();

  // Grow tab state, named after the prototype's keys.
  String gSec = 'insights', gCond = 'normal', gFmt = 'status';
  List<int> stock = [4, 6, 3, 5, 2, 0];
  Map<String, String> leads = {};
  Set<String> tips = {}, answered = {}, vids = {};
  int shareP = 0, dropP = 1, dropPct = 10, dropH = 24, depPct = 30, depDays = 14, boostP = 0, boostD = 3, boostLiveP = 0, boostLiveD = 3;
  bool dropOn = true, depOn = true, boosting = false, synced = false, waBtn = true, promo = true, repeat = true;

  void set(VoidCallback f) => setState(f);
  void toast(String m) => say(context, m);

  bool get isNew => demo == 'new';
  bool get paused => demo == 'paused';
  int get completed => isNew ? 2 : 34;
  int get trust => isNew ? 54 : (paused ? 55 : 92);
  bool get eligible => demo == 'eligible';
  bool get lowTrust => gCond == 'trust';
  bool get offline => gCond == 'offline';
  bool get noWa => gCond == 'nowa';

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Signed-in sellers see their own shop; the sample shop is for the preview mode only.
    if (!ref.watch(guestModeProvider)) return _realPage();
    final showTab = tab == 'grow' && !owner ? 'shop' : tab;
    return Scaffold(
      backgroundColor: SC.page,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(children: [
            Expanded(
              child: ListView(padding: EdgeInsets.zero, children: [
                _header(),
                if (owner && !eligible && !paused) _lockedOwner(),
                if (!owner && !eligible) _lockedBuyer(),
                if (owner && paused) _pausedNote(),
                if (eligible) ...[
                  _escrowBar(),
                  if (owner) _thisWeek(),
                  _tabs(showTab),
                  if (showTab == 'shop') _shop(),
                  if (showTab == 'reviews') _reviews(),
                  if (showTab == 'about') _about(),
                  if (showTab == 'grow') _growTab(),
                ],
                SizedBox(height: owner ? 28 : 16),
              ]),
            ),
            if (!owner && eligible) _buyerBar(),
          ]),
        ),
      ),
    );
  }

  Widget _glass({required Widget child, double? width, VoidCallback? onTap, double radius = 12, EdgeInsets padding = EdgeInsets.zero}) => Material(
        color: AppColors.onHeroTile,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Container(width: width, height: 36, padding: padding, alignment: Alignment.center, child: child)),
      );

  Widget _header([StoreHead? real]) {
    final top = MediaQuery.paddingOf(context).top;
    final sampleBadges = <(IconData, String, Color, Color)>[
      (PhosphorIconsFill.sealCheck, 'ID verified', SC.greenBg, SC.greenDark),
      (PhosphorIconsFill.buildings, 'CAC registered', SC.blueBg, SC.navy),
      (PhosphorIconsFill.shootingStar, 'Trust $trust', trust < 60 ? SC.redBg : AppColors.blueWash, trust < 60 ? SC.red : AppColors.blue800),
      isNew ? (PhosphorIconsFill.sparkle, 'New seller', SC.blueBg, SC.blueInk) : (PhosphorIconsFill.medal, 'Silver seller', SC.soft, AppColors.grey900),
      if (eligible) (PhosphorIconsFill.lightning, 'Replies in ~5 min', SC.amberBg, SC.brown),
    ];
    final sampleStats = [('$completed', 'Sales'), (isNew ? '—' : (paused ? '4.6★' : '4.9★'), 'Rating'), (isNew ? '—' : (paused ? '91%' : '97%'), 'On time'), (paused ? '1' : '0', 'Disputes lost')];
    final h = real ?? StoreHead('Tunde’s Gadgets', 'TB', 'cleer.ng/tunde', 'Phones, laptops & accessories · Ikeja, Lagos', true, sampleBadges, sampleStats, sample: true);
    final badges = h.badges, stats = h.stats;
    return Stack(children: [
      Container(
        height: 96 + (top > 0 ? top : 54),
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: Stack(fit: StackFit.expand, children: [
          Opacity(opacity: .55, child: Image.asset('assets/images/store_header.jpg', fit: BoxFit.cover, filterQuality: FilterQuality.medium)),
          Padding(
            padding: EdgeInsets.fromLTRB(16, (top > 0 ? top : 54) + 2, 16, 0),
            child: Align(
              alignment: Alignment.topCenter,
              child: Row(children: [
                _glass(width: 36, onTap: () => Navigator.of(context).maybePop(), child: const PhosphorIcon(PhosphorIconsRegular.arrowLeft, size: 18, color: AppColors.onHero)),
                const Spacer(),
                if (owner) ...[
                  _glass(
                    radius: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SellerCardScreen())),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const PhosphorIcon(PhosphorIconsFill.identificationCard, size: 14, color: AppColors.onHero),
                      const SizedBox(width: 5),
                      Text('Card', style: pt(12, w: w6, c: AppColors.onHero)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  _glass(
                    radius: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    onTap: () => SellerBadgeRoute().push(context),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 14, color: AppColors.onHero),
                      const SizedBox(width: 5),
                      Text('Badge', style: pt(12, w: w6, c: AppColors.onHero)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                ],
                _glass(width: 36, onTap: () => _shareStore(h.link), child: const PhosphorIcon(PhosphorIconsBold.shareNetwork, size: 17, color: AppColors.onHero)),
              ]),
            ),
          ),
        ]),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(16, 50 + (top > 0 ? top : 54), 16, 0),
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            margin: const EdgeInsets.only(top: 0),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: SC.line),
              boxShadow: const [BoxShadow(color: AppColors.secondaryA45, blurRadius: 28, spreadRadius: -18, offset: Offset(0, 12))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                const SizedBox(width: 84, height: 32),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: SC.seg, borderRadius: BorderRadius.circular(10)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final (isOwner, label, icon) in [(true, 'Mine', PhosphorIconsBold.pencilSimple), (false, 'Buyer view', PhosphorIconsBold.eye)])
                      GestureDetector(
                        onTap: () => set(() => owner = isOwner),
                        child: Container(
                          height: 26,
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          decoration: BoxDecoration(color: owner == isOwner ? Colors.white : Colors.transparent, borderRadius: BorderRadius.circular(7)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            PhosphorIcon(icon, size: 11, color: owner == isOwner ? AppColors.brandDeep : SC.grey),
                            const SizedBox(width: 4),
                            Text(label, style: pt(11, w: w6, c: owner == isOwner ? AppColors.brandDeep : SC.grey)),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ]),
              if (h.sample) const SizedBox(height: 8),
              if (h.sample) Row(children: [
                Text('Demo seller:', style: pt(10, c: SC.grey2)),
                for (final (k, t) in [('eligible', 'Proven'), ('new', 'New seller'), ('paused', 'Paused')]) ...[const SizedBox(width: 6), _demoChip(t, demo == k, () => set(() => demo = k))],
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Flexible(child: Text(h.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(21, w: w6, c: SC.ink, ls: -.01))),
                if (h.verified) ...[const SizedBox(width: 6), const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 18, color: SC.green)],
              ]),
              const SizedBox(height: 3),
              if (h.subtitle.isNotEmpty) Text(h.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: pt(12, c: SC.grey)),
              const SizedBox(height: 3),
              Text(h.link, style: pt(12, w: w6, c: AppColors.brandDeep)),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final b in badges)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(color: b.$3, borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      PhosphorIcon(b.$1, size: 11, color: b.$4),
                      const SizedBox(width: 4),
                      Text(b.$2, style: pt(11, w: w6, c: b.$4)),
                    ]),
                  ),
              ]),
              const SizedBox(height: 12),
              const Divider(height: 1, color: SC.hair),
              const SizedBox(height: 12),
              IntrinsicHeight(
                child: Row(children: [
                  for (final (i, s) in stats.indexed) ...[
                    if (i > 0) const VerticalDivider(width: 1, color: SC.hair),
                    Expanded(
                      child: Column(children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(s.$1.replaceAll('★', ''), style: pt(15, w: w6, c: SC.navy)),
                          if (s.$1.endsWith('★')) const Padding(padding: EdgeInsets.only(left: 1), child: PhosphorIcon(PhosphorIconsFill.star, size: 13, color: SC.navy)),
                        ]),
                        const SizedBox(height: 1),
                        Text(s.$2, textAlign: TextAlign.center, style: pt(10, c: SC.grey)),
                      ]),
                    ),
                  ],
                ]),
              ),
            ]),
          ),
          Positioned(
            left: 16,
            top: -24,
            child: Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: SC.sky,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white, width: 4),
                boxShadow: const [BoxShadow(color: AppColors.secondaryA15, blurRadius: 12, offset: Offset(0, 4))],
              ),
              child: Text(h.initials, style: pt(24, w: w6, c: SC.navy)),
            ),
          ),
        ]),
      ),
    ]);
  }

  Widget _demoChip(String t, bool on, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: on ? AppColors.brandTint : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: on ? AppColors.brandDeep : SC.chipLine)),
          child: Text(t, style: pt(10, w: w6, c: on ? AppColors.brandDeep : SC.text)),
        ),
      );

  Widget _card({required Widget child, EdgeInsets margin = const EdgeInsets.fromLTRB(16, 12, 16, 0), EdgeInsets padding = const EdgeInsets.all(14), Color color = Colors.white, Color border = SC.line, double radius = 16}) => Container(
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius), border: Border.all(color: border)),
        child: child,
      );

  Widget _lockedOwner([List<(String, String, bool)>? realReqs]) {
    final sampleReqs = <(String, String, bool)>[
      ('ID & selfie verified', 'NIN or BVN · one real, accountable person behind the shop', true),
      ('5+ completed transactions', '$completed of 5 done', completed >= 5),
      ('Trust score 60 or higher', 'Yours: $trust', trust >= 60),
      ('No lost disputes in 90 days', 'Clean record', true),
      ('Payout bank in your name', isNew ? 'Add one that matches your ID' : 'Matched to your ID', !isNew),
    ];
    final reqs = realReqs ?? sampleReqs;
    final met = reqs.where((r) => r.$3).length;
    return _card(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: SC.amberBg, borderRadius: BorderRadius.circular(12)),
            child: const Center(child: PhosphorIcon(PhosphorIconsFill.lockKey, size: 22, color: SC.amber)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Your storefront unlocks soon', style: pt(16, w: w6, c: SC.ink)),
              const SizedBox(height: 2),
              Text('Storefronts are for proven sellers, so buyers can trust every shop on Cleer.', style: pt(12, c: SC.grey)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(value: met / reqs.length, minHeight: 8, backgroundColor: SC.hair, valueColor: const AlwaysStoppedAnimation(SC.green)),
            ),
          ),
          const SizedBox(width: 8),
          Text('$met of ${reqs.length}', style: pt(12, w: w6, c: SC.greenDark)),
        ]),
        for (final r in reqs) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: r.$3 ? AppColors.green050 : SC.page, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              PhosphorIcon(r.$3 ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle, size: 20, color: r.$3 ? SC.green : AppColors.grey300),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.$1, style: pt(13, w: w6, c: SC.ink)),
                  const SizedBox(height: 1),
                  Text(r.$2, style: pt(11, c: SC.grey)),
                ]),
              ),
              if (!r.$3) const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: SC.grey2),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: SC.blueBg, borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const PhosphorIcon(PhosphorIconsFill.info, size: 16, color: SC.navy),
            const SizedBox(width: 8),
            Expanded(child: Text('Until then you can still sell with payment links. Every safe sale counts toward unlocking your store.', style: pt(12, c: SC.blueInk, h: 1.45))),
          ]),
        ),
        const SizedBox(height: 12),
        _solidButton('Create a payment link instead', icon: PhosphorIconsBold.linkSimple, height: 48, radius: 12, size: 14, onTap: () => PaymentLinksRoute().push(context)),
      ]),
    );
  }

  Widget _lockedBuyer() => _card(
        margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        child: Column(children: [
          const PhosphorIcon(PhosphorIconsDuotone.storefront, size: 40, color: AppColors.blue400),
          const SizedBox(height: 8),
          Text('This store isn’t open yet', style: pt(16, w: w6, c: SC.ink)),
          const SizedBox(height: 8),
          Text('Cleer only opens storefronts for verified sellers with a proven record. If this seller sent you a payment link, you can still pay safely through it.', textAlign: TextAlign.center, style: pt(12, c: SC.grey, h: 1.5)),
        ]),
      );

  Widget _pausedNote() => _card(
        margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        color: SC.redBg,
        border: SC.redLine,
        radius: 14,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const PhosphorIcon(PhosphorIconsFill.pauseCircle, size: 20, color: SC.red),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(TextSpan(style: pt(12, c: SC.redInk, h: 1.45), children: const [
              TextSpan(text: 'Storefront paused. ', style: TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: 'Your trust score dropped below 60 after a lost dispute. Buyers can’t see your store until it’s back above 60 or Cleer reviews it. Payment links still work.'),
            ])),
          ),
        ]),
      );

  Widget _escrowBar() => _card(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        color: SC.greenBg,
        border: SC.greenLine,
        radius: 14,
        child: Row(children: [
          const PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 20, color: SC.green),
          const SizedBox(width: 10),
          Expanded(child: Text('Pay through Cleer. Tunde only gets paid after you confirm delivery.', style: pt(12, c: SC.greenText, h: 1.4))),
        ]),
      );

  Widget _thisWeek() => _card(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(children: [
          Row(children: [
            Expanded(child: Text('This week', style: pt(13, w: w6, c: SC.ink))),
            Text('↑ 18% vs last week', style: pt(11, w: w6, c: SC.greenDark)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            for (final (i, w) in [('1,284', 'Store views'), ('14', 'Orders'), ('₦3.2m', 'Held safely')].indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(color: SC.page, borderRadius: BorderRadius.circular(10)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(w.$1, style: pt(15, w: w6, c: SC.navy)),
                    const SizedBox(height: 1),
                    Text(w.$2, style: pt(10, c: SC.grey)),
                  ]),
                ),
              ),
            ],
          ]),
        ]),
      );

  Widget _tabs(String current) {
    final soldOut = stock.where((n) => n == 0).length;
    final items = [('shop', 'Shop', '${_products.length - (owner ? 0 : soldOut)}'), ('reviews', 'Reviews', '28'), ('about', 'About', ''), if (owner) ('grow', 'Grow', '')];
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: SC.seg, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        for (final t in items)
          Expanded(
            child: GestureDetector(
              onTap: () => set(() => tab = t.$1),
              child: Container(
                height: 34,
                decoration: BoxDecoration(
                  color: current == t.$1 ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: current == t.$1 ? const [BoxShadow(color: AppColors.blackA08, blurRadius: 2, offset: Offset(0, 1))] : null,
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(t.$2, style: pt(13, w: w6, c: current == t.$1 ? AppColors.brandDeep : SC.grey)),
                  if (t.$3.isNotEmpty) ...[const SizedBox(width: 5), Text(t.$3, style: pt(11, w: w6, c: current == t.$1 ? AppColors.brandDeep : SC.grey))],
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _pillChip(String t, bool on, VoidCallback onTap, {String? count, IconData? icon, int badge = 0, double height = 32, double pad = 13}) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: height,
          padding: EdgeInsets.symmetric(horizontal: pad),
          decoration: BoxDecoration(color: on ? AppColors.brandTint : Colors.white, borderRadius: BorderRadius.circular(height / 2), border: Border.all(color: on ? AppColors.brandDeep : (height == 32 && icon == null ? SC.line : SC.chipLine))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[PhosphorIcon(icon, size: 12, color: on ? AppColors.brandDeep : SC.text), const SizedBox(width: 5)],
            Text(t, style: pt(12, w: w6, c: on ? AppColors.brandDeep : SC.text)),
            if (count != null) ...[const SizedBox(width: 5), Text(count, style: pt(12, w: w6, c: on ? AppColors.brandDeep : SC.grey))],
            if (badge > 0) ...[
              const SizedBox(width: 5),
              Container(
                height: 16,
                constraints: const BoxConstraints(minWidth: 16),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: SC.red, borderRadius: BorderRadius.circular(8)),
                child: Text('$badge', style: pt(10, w: w6, c: Colors.white, h: 1)),
              ),
            ],
          ]),
        ),
      );

  Widget _solidButton(String label, {IconData? icon, Color bg = SC.mint, Color fg = SC.navy, Color? border, double height = 42, double radius = 11, double size = 13, VoidCallback? onTap, Color? iconColor}) => Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: border == null ? BorderSide.none : BorderSide(color: border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: height,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (icon != null) ...[PhosphorIcon(icon, size: size + 2, color: iconColor ?? fg), const SizedBox(width: 6)],
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(size, w: w6, c: fg))),
            ]),
          ),
        ),
      );

  Widget _shop() {
    final q = query.text.trim().toLowerCase();
    final dropLive = dropOn && !lowTrust;
    final items = [
      for (final (i, p) in _products.indexed)
        if ((shelf == 'All' || p.$3 == shelf) && (q.isEmpty || p.$1.toLowerCase().contains(q)) && (owner || stock[i] > 0)) (i, p),
    ];
    final cards = <Widget>[
      if (owner)
        _DashedTile(
          onTap: () => PaymentLinksRoute().push(context),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(width: 44, height: 44, decoration: const BoxDecoration(color: SC.blueBg, shape: BoxShape.circle), child: const Center(child: PhosphorIcon(PhosphorIconsBold.plus, size: 22, color: SC.blue))),
            const SizedBox(height: 6),
            Text('Add product', style: pt(13, w: w6, c: AppColors.brandDeep)),
            const SizedBox(height: 6),
            Text('Creates a payment link', style: pt(11, c: SC.grey)),
          ]),
        ),
      for (final (i, p) in items) _productCard(i, p, dropLive),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: SC.line)),
          child: Row(children: [
            const PhosphorIcon(PhosphorIconsRegular.magnifyingGlass, size: 18, color: SC.grey2),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: query,
                onChanged: (_) => set(() {}),
                style: pt(14, c: SC.ink),
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: 'Search this store',
                  hintStyle: pt(14, c: SC.grey),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (i, c) in _shelves.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              _pillChip(c, shelf == c, () => set(() => shelf = c), count: '${c == 'All' ? _products.length : _products.where((p) => p.$3 == c).length}'),
            ],
          ]),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < cards.length; i += 2)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: cards[i]),
                const SizedBox(width: 10),
                Expanded(child: i + 1 < cards.length ? cards[i + 1] : const SizedBox.shrink()),
              ]),
            ),
          ),
        if (items.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text('No products match “${query.text}”.', textAlign: TextAlign.center, style: pt(13, c: SC.grey))),
      ]),
    );
  }

  Widget _productCard(int i, _Product p, bool dropLive) {
    final oos = stock[i] == 0, drop = dropLive && i == dropP;
    final tag = oos ? 'Out of stock · hidden' : (drop ? '−$dropPct% · 23h left' : (p.$7 == 'Only 2 left' ? '' : p.$7));
    final low = stock[i] > 0 && stock[i] <= 3, live = _viewing[i] >= 3;
    final price = drop ? (p.$2 * (100 - dropPct) / 100 / 100).round() * 100 : p.$2;
    Widget line(IconData icon, String t, Color c, {FontWeight w = w6}) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            PhosphorIcon(icon, size: 10, color: c),
            const SizedBox(width: 4),
            Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(10, w: w, c: c))),
          ]),
        );
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: SC.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: owner ? () => toast('${p.$1} · product page') : _buy,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            height: 116,
            color: p.$5,
            child: Stack(children: [
              Center(child: PhosphorIcon(p.$4, size: 44, color: p.$6)),
              if (tag.isNotEmpty)
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(color: oos ? SC.soft : (drop ? SC.redBg : Colors.white), borderRadius: BorderRadius.circular(20)),
                    child: Text(tag, style: pt(11, w: w6, c: oos ? SC.grey : (drop ? SC.red : SC.navy))),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.$1, style: pt(13, w: w6, c: SC.ink)),
                const SizedBox(height: 4),
                Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 6, children: [
                  Text(naira(price), style: pt(15, w: w6, c: SC.navy)),
                  if (drop) Text(naira(p.$2), style: pt(11, c: SC.grey2).copyWith(decoration: TextDecoration.lineThrough)),
                ]),
                if (!oos && (low || live)) line(low ? PhosphorIconsFill.package : PhosphorIconsFill.eye, low ? 'Only ${stock[i]} left' : '${_viewing[i]} viewing now', low ? SC.red : SC.brown),
                if (depOn && p.$2 >= 100000 && !oos) line(PhosphorIconsFill.coins, 'Pay small-small · $depPct% now', SC.greenDark),
                line(PhosphorIconsFill.truck, p.$3 == 'Accessories' ? 'Courier · rider · pickup' : 'Courier · pickup in Ikeja', SC.grey, w: FontWeight.w400),
                const Spacer(),
                if (owner) ...[
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: SC.hair),
                  const SizedBox(height: 8),
                  Row(children: [
                    const PhosphorIcon(PhosphorIconsRegular.eye, size: 11, color: SC.grey),
                    const SizedBox(width: 6),
                    Text('${p.$8}', style: pt(10, c: SC.grey)),
                    const SizedBox(width: 10),
                    const PhosphorIcon(PhosphorIconsRegular.shoppingBag, size: 11, color: SC.grey),
                    const SizedBox(width: 6),
                    Text('${p.$9} sold', style: pt(10, c: SC.grey)),
                    const Spacer(),
                    Text('Edit', style: pt(10, w: w6, c: AppColors.brandDeep)),
                  ]),
                ] else ...[
                  const SizedBox(height: 8),
                  _solidButton('Buy safely', icon: PhosphorIconsFill.lockSimple, iconColor: SC.navy, fg: SC.navy, height: 32, radius: 9, size: 12, onTap: _buy),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  void _buy() => guestGuard(context, ref, () => CreateAgreementRoute(type: AgreementType.send).push(context));

  Widget _reviews() => Column(children: [
        _card(
          child: Row(children: [
            Column(children: [
              Text('4.9', style: pt(34, w: w6, c: SC.navy, h: 1)),
              const SizedBox(height: 2),
              Row(mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < 5; i++) const PhosphorIcon(PhosphorIconsFill.star, size: 12, color: SC.star)]),
              const SizedBox(height: 2),
              Text('28 reviews', style: pt(10, c: SC.grey)),
            ]),
            const SizedBox(width: 16),
            Expanded(
              child: Column(children: [
                for (final (n, c) in [(5, 25), (4, 2), (3, 1), (2, 0), (1, 0)])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      SizedBox(width: 8, child: Text('$n', style: pt(10, c: SC.grey))),
                      const SizedBox(width: 6),
                      Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: c / 28, minHeight: 6, backgroundColor: SC.hair, valueColor: const AlwaysStoppedAnimation(SC.star)))),
                      const SizedBox(width: 6),
                      SizedBox(width: 16, child: Text('$c', textAlign: TextAlign.right, style: pt(10, c: SC.grey))),
                    ]),
                  ),
              ]),
            ),
          ]),
        ),
        for (final (i, r) in const [
          ('Chidi O.', 'Phone came sealed, exactly as described. Paying through Cleer made it stress-free.', 'iPhone 14 · 2 weeks ago'),
          ('Amaka E.', 'Fast delivery to Lekki and very responsive on chat.', 'AirPods Pro · last month'),
          ('Seyi A.', 'Second time buying. Trustworthy seller.', 'Apple Watch · last month'),
        ].indexed)
          _card(
            margin: EdgeInsets.fromLTRB(16, i == 0 ? 10 : 8, 16, 0),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(r.$1, style: pt(13, w: w6, c: SC.ink))),
                for (var s = 0; s < 5; s++) const PhosphorIcon(PhosphorIconsFill.star, size: 11, color: SC.star),
              ]),
              const SizedBox(height: 5),
              Text(r.$2, style: pt(13, c: SC.text, h: 1.45)),
              const SizedBox(height: 5),
              Row(children: [
                const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 11, color: SC.green),
                const SizedBox(width: 4),
                Expanded(child: Text('Verified purchase via Cleer · ${r.$3}', style: pt(11, c: SC.grey))),
              ]),
            ]),
          ),
      ]);

  Widget _about() => Column(children: [
        _card(child: Text('New and UK-used phones and laptops, tested before dispatch. Every device comes with its IMEI on the listing and a 7-day swap if it isn’t as described.', style: pt(13, c: SC.text, h: 1.55))),
        _card(
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final (i, r) in const [
              (PhosphorIconsBold.truck, 'Delivery', 'GIG courier · own rider in Lagos · pickup in Ikeja'),
              (PhosphorIconsBold.arrowsClockwise, 'Returns', '7-day swap if not as described'),
              (PhosphorIconsBold.clock, 'Hours', 'Mon–Sat · 9am–7pm'),
              (PhosphorIconsBold.mapPin, 'Location', 'Computer Village, Ikeja'),
              (PhosphorIconsBold.buildings, 'Business', 'Tunde’s Gadgets · BN 3456789'),
              (PhosphorIconsBold.calendar, 'On Cleer since', 'March 2024'),
            ].indexed)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: SC.hair))),
                child: Row(children: [
                  Container(width: 34, height: 34, decoration: BoxDecoration(color: SC.blueBg, borderRadius: BorderRadius.circular(10)), child: Center(child: PhosphorIcon(r.$1, size: 17, color: SC.navy))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.$2, style: pt(11, c: SC.grey)),
                      const SizedBox(height: 1),
                      Text(r.$3, style: pt(13, w: w6, c: SC.ink)),
                    ]),
                  ),
                ]),
              ),
          ]),
        ),
      ]);

  Widget _buyerBar() => Container(
        padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + MediaQuery.paddingOf(context).bottom),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: SC.line))),
        child: Row(children: [
          Expanded(
            flex: 10,
            child: waBtn
                ? _solidButton('WhatsApp', icon: PhosphorIconsFill.whatsappLogo, bg: SC.greenBg, fg: SC.greenDark, border: SC.greenLine, height: 48, radius: 12, size: 14,
                    onTap: () => toast(noWa ? 'WhatsApp isn’t installed · order link copied instead' : 'Opening WhatsApp with your order and a safe pay link…'))
                : _solidButton('Message', icon: PhosphorIconsBold.chatText, bg: Colors.white, fg: SC.navy, border: AppColors.brandLine, height: 48, radius: 12, size: 14, onTap: () => toast('Message sent to Tunde')),
          ),
          const SizedBox(width: 8),
          Expanded(flex: 14, child: _solidButton('Pay any amount', icon: PhosphorIconsFill.lockSimple, bg: SC.mint, fg: SC.greenInk, height: 48, radius: 12, size: 14, onTap: _buy)),
        ]),
      );
}

class _DashedTile extends StatelessWidget {
  const _DashedTile({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => CustomPaint(
        foregroundPainter: const _DashedBorder(),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 232), child: Center(child: child))),
        ),
      );
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder();
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(.75), const Radius.circular(16)));
    final paint = Paint()
      ..color = AppColors.brandLine
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 8) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }
  @override
  bool shouldRepaint(_DashedBorder old) => false;
}
