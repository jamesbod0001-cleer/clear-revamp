part of 'store_proto_screen.dart';

const _okIcon = PhosphorIconsFill.checkCircle, _infoIcon = PhosphorIconsFill.info, _warnIcon = PhosphorIconsFill.warning;
typedef _Rule = (IconData, Color, String);
_Rule _ok(String t) => (_okIcon, SC.green, t);
_Rule _info(String t) => (_infoIcon, SC.blue, t);
_Rule _warn(String t) => (_warnIcon, SC.amber, t);

const _leadList = [
  ('co', 'Chidi O.', 'iPhone 15 Pro Max', 1150000, 'Left at payment method · 2h ago', 'auto'),
  ('fa', 'Funmi A.', 'AirPods Pro 2', 185000, 'Card declined · 5h ago', 'auto'),
  ('ib', 'Ibrahim B.', 'MacBook Air M2', 1350000, 'Left at review · yesterday', 'nudged'),
  ('ne', 'Ngozi E.', 'Galaxy S24 Ultra', 980000, 'Left at payment · 2 days ago', 'optout'),
  ('kd', 'Kunle D.', 'HP EliteBook 840', 520000, 'Came back and paid · today', 'paid'),
];

extension _Grow on StoreProtoState {
  int get _openLeads => _leadList.where((l) => (leads[l.$1] ?? l.$6) == 'auto').length;
  String _short(String name) => name.split(' ').take(2).join(' ');

  Widget _sectionCard({required IconData icon, required String title, required String sub, required List<Widget> children}) => _card(
        margin: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(width: 34, height: 34, decoration: BoxDecoration(color: SC.blueBg, borderRadius: BorderRadius.circular(10)), child: Center(child: PhosphorIcon(icon, size: 17, color: SC.navy))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: pt(14, w: w6, c: SC.ink)),
                const SizedBox(height: 1),
                Text(sub, style: pt(11, c: SC.grey, h: 1.4)),
              ]),
            ),
          ]),
          for (final c in children) ...[const SizedBox(height: 10), c],
        ]),
      );

  Widget _rules(List<_Rule> rules) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: SC.page, borderRadius: BorderRadius.circular(12)),
        child: Column(children: [
          for (final (i, r) in rules.indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.only(top: 1), child: PhosphorIcon(r.$1, size: 14, color: r.$2)),
                const SizedBox(width: 8),
                Expanded(child: Text(r.$3, style: pt(11, c: SC.text, h: 1.45))),
              ]),
            ),
        ]),
      );

  Widget _caps(String t) => Text(t.toUpperCase(), style: pt(11, w: w6, c: SC.label, ls: .05));
  Widget _divided(Widget child) => Container(padding: const EdgeInsets.only(top: 10), decoration: const BoxDecoration(border: Border(top: BorderSide(color: SC.hair))), child: child);
  Widget _chipWrap(List<Widget> chips) => Wrap(spacing: 6, runSpacing: 6, children: chips);
  Widget _chip(String t, bool on, VoidCallback onTap) => _pillChip(t, on, onTap, height: 30, pad: 11);

  Widget _toggleRow(String title, String sub, bool on, VoidCallback onTap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: pt(13, w: w6, c: SC.ink)),
              const SizedBox(height: 1),
              Text(sub, style: pt(11, c: SC.grey, h: 1.4)),
            ]),
          ),
          const SizedBox(width: 10),
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 40,
            height: 24,
            padding: const EdgeInsets.all(2),
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(color: on ? SC.green : AppColors.grey200, borderRadius: BorderRadius.circular(12)),
            child: Container(width: 20, height: 20, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: AppColors.blackA20, blurRadius: 2, offset: Offset(0, 1))])),
          ),
        ]),
      );

  Widget _smallBtn(String label, {IconData? icon, Color bg = SC.mint, Color fg = SC.navy, double height = 30, double size = 12, VoidCallback? onTap}) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: height,
          padding: EdgeInsets.symmetric(horizontal: height == 30 ? 11 : 10),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(height == 30 ? 9 : 8)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[PhosphorIcon(icon, size: size, color: fg), const SizedBox(width: 4)],
            Text(label, style: pt(size, w: w6, c: fg)),
          ]),
        ),
      );

  Widget _growTab() {
    final qaLeft = answered.length >= 2 ? 0 : 2 - answered.length;
    final nav = <(String, String, IconData, int)>[
      ('insights', 'Insights', PhosphorIconsBold.chartLineUp, 0),
      ('leads', 'Warm leads', PhosphorIconsBold.userFocus, _openLeads),
      ('share', 'Share', PhosphorIconsBold.shareNetwork, 0),
      ('offers', 'Offers', PhosphorIconsBold.tag, 0),
      ('deposit', 'Pay small-small', PhosphorIconsBold.coins, 0),
      ('listings', 'Listings', PhosphorIconsBold.package, qaLeft),
      ('boost', 'Boost', PhosphorIconsBold.rocketLaunch, 0),
    ];
    final banner = offline
        ? (SC.amberBg, AppColors.warningLight, PhosphorIconsFill.wifiSlash, SC.amber, SC.amberInk, 'You’re offline. Share cards are saved to your phone and post when you’re back online. Prices and stock changes sync later.')
        : noWa
            ? (SC.blueBg, AppColors.blue200, PhosphorIconsFill.whatsappLogo, SC.blue, SC.blueInk, 'WhatsApp isn’t installed on this phone. Share buttons copy your link instead, and the catalogue syncs once you install WhatsApp Business.')
            : lowTrust
                ? (SC.redBg, SC.redLine, PhosphorIconsFill.shootingStar, SC.red, SC.redInk, 'Trust score 64. Boost and price drops unlock at 70. Everything else still works.')
                : null;
    final sections = switch (gSec) {
      'leads' => _leadsSection(),
      'share' => _shareSection(),
      'offers' => _offersSection(),
      'deposit' => _depositSection(),
      'listings' => _listingsSection(),
      'boost' => _boostSection(),
      _ => _insightsSection(),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Ink(
          decoration: HeroCard.decoration(radius: 16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => const BusinessToolsRoute().push(context),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Container(width: 40, height: 40, decoration: BoxDecoration(color: AppColors.onHeroTile, borderRadius: BorderRadius.circular(12)), child: const Center(child: PhosphorIcon(PhosphorIconsFill.briefcase, size: 20, color: AppColors.onHero))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Business tools · Autopilot', style: pt(14, w: w6, c: AppColors.onHero)),
                    const SizedBox(height: 2),
                    Text('Autopilot, stock, customers, promote, split payouts and more.', style: pt(12, c: AppColors.onHeroSoft, h: 1.4)),
                  ]),
                ),
                const SizedBox(width: 12),
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: AppColors.onHero),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (i, n) in nav.indexed) ...[if (i > 0) const SizedBox(width: 6), _pillChip(n.$2, gSec == n.$1, () => set(() => gSec = n.$1), icon: n.$3, badge: n.$4, pad: 12)],
          ]),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 5, runSpacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('Demo:', style: pt(10, c: SC.grey2)),
          for (final (k, t) in [('normal', 'Normal'), ('nowa', 'No WhatsApp'), ('offline', 'Offline'), ('trust', 'Trust 64')]) _demoChip(t, gCond == k, () => set(() => gCond = k)),
        ]),
        if (banner != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: banner.$1, borderRadius: BorderRadius.circular(12), border: Border.all(color: banner.$2)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PhosphorIcon(banner.$3, size: 18, color: banner.$4),
              const SizedBox(width: 10),
              Expanded(child: Text(banner.$6, style: pt(12, c: banner.$5, h: 1.45))),
            ]),
          ),
        ],
        for (final s in sections) ...[const SizedBox(height: 10), s],
      ]),
    );
  }

  // ---------------------------------------------------------------- Insights
  List<Widget> _insightsSection() {
    const funnel = [('Store & product views', 1284, ''), ('Opened a product', 412, '68% left without opening a product'), ('Started checkout', 58, '86% of product viewers didn’t start checkout'), ('Paid through Cleer', 14, '76% dropped at payment, your biggest leak')];
    const tipDefs = [
      ('photo', 'Add a 2nd photo to Galaxy S24 Ultra', 'Listings with 3+ photos sell faster', '+18% sales', 'Add photo'),
      ('video', 'Add a 20s video to MacBook Air M2', 'Buyers trust tested laptops on video', '+32% views', 'Add video'),
      ('dep', 'Turn on pay small-small for laptops', '41% of laptop checkouts drop at the full price', '+22% checkouts', 'Turn on'),
      ('reply', 'Answer 2 open questions', 'Unanswered questions stall sales', '+9% sales', 'Answer'),
    ];
    String n(int v) => naira(v).substring(1);
    return [
      _card(
        margin: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Expanded(child: Text('Your sales funnel', style: pt(14, w: w6, c: SC.ink))), Text('Last 7 days', style: pt(11, c: SC.grey))]),
          for (final (i, f) in funnel.indexed) ...[
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: Text(f.$1, style: pt(12, c: SC.text))), Text(n(f.$2), style: pt(14, w: w6, c: SC.navy))]),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(value: (f.$2 / 1284).clamp(.03, 1.0), minHeight: 8, backgroundColor: SC.hair, valueColor: AlwaysStoppedAnimation(i == 3 ? SC.mint : AppColors.brandDeep), borderRadius: BorderRadius.circular(5)),
            ),
            if (f.$3.isNotEmpty) ...[const SizedBox(height: 4), Text(f.$3, style: pt(10, w: w6, c: i == 3 ? SC.red : SC.grey))],
          ],
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => set(() => gSec = 'leads'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: SC.amberBg, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                const PhosphorIcon(PhosphorIconsFill.fire, size: 18, color: SC.amber),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(TextSpan(style: pt(12, c: SC.amberInk, h: 1.4), children: [
                    const TextSpan(text: 'Biggest leak: checkout. ', style: TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: '58 started paying, 14 finished. $_openLeads warm leads can still be nudged.'),
                  ])),
                ),
                const SizedBox(width: 10),
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: SC.amber),
              ]),
            ),
          ),
        ]),
      ),
      _sectionCard(icon: PhosphorIconsBold.lightbulb, title: 'Quick wins', sub: 'Based on what sells for similar shops on Cleer. Tap to fix.', children: [
        for (final t in tipDefs)
          Builder(builder: (_) {
            final done = tips.contains(t.$1);
            return _divided(Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t.$2, style: pt(13, w: w6, c: done ? SC.grey : SC.ink)),
                  const SizedBox(height: 2),
                  Text(done ? 'Done · we’ll measure the effect over 7 days' : t.$3, style: pt(11, c: SC.grey)),
                ]),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(color: SC.greenBg, borderRadius: BorderRadius.circular(6)),
                child: Text(t.$4, style: pt(10, w: w7, c: SC.greenDark)),
              ),
              const SizedBox(width: 10),
              _smallBtn(done ? '✓ Done' : t.$5, bg: done ? SC.greenBg : SC.mint, fg: done ? SC.greenDark : SC.navy, onTap: () {
                if (done) return;
                if (t.$1 == 'dep') {
                  set(() {
                    depOn = true;
                    tips = {...tips, 'dep'};
                  });
                  return toast('Pay small-small is on for items over ₦100,000');
                }
                if (t.$1 == 'reply' || t.$1 == 'video') return set(() => gSec = 'listings');
                set(() => tips = {...tips, t.$1});
                toast('Photo added to Galaxy S24 Ultra');
              }),
            ]));
          }),
      ]),
    ];
  }

  // ---------------------------------------------------------------- Warm leads
  List<Widget> _leadsSection() => [
        _sectionCard(
          icon: PhosphorIconsBold.userFocus,
          title: 'Warm leads',
          sub: 'Buyers who started paying but didn’t finish. Cleer sends one WhatsApp reminder after 1 hour. You can nudge once more a day.',
          children: [
            for (final l in _leadList)
              Builder(builder: (_) {
                final st = leads[l.$1] ?? l.$6;
                final m = switch (st) {
                  'nudged' => ('You nudged them · next nudge tomorrow', SC.grey, 'Nudged', PhosphorIconsBold.check, SC.soft, SC.grey),
                  'optout' => ('Turned off reminders · we won’t message them', SC.grey, 'Opted out', PhosphorIconsBold.bellSlash, SC.soft, SC.grey2),
                  'paid' => ('Paid ✓ · now in your orders', SC.greenDark, 'Paid', PhosphorIconsFill.checkCircle, SC.greenBg, SC.greenDark),
                  _ => ('Auto-reminder sent 1h after', SC.brown, 'Nudge on WhatsApp', PhosphorIconsFill.whatsappLogo, SC.wa, SC.greenInk),
                };
                return _divided(Row(children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: st == 'paid' ? SC.greenBg : SC.blueBg, shape: BoxShape.circle),
                    child: Text(l.$2.split(' ').map((x) => x[0]).join(), style: pt(12, w: w6, c: st == 'paid' ? SC.greenDark : SC.navy)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${l.$2} · ${naira(l.$4)}', style: pt(13, w: w6, c: SC.ink)),
                      const SizedBox(height: 2),
                      Text('${l.$3} · ${l.$5}', maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(11, c: SC.grey)),
                      const SizedBox(height: 2),
                      Text(m.$1, style: pt(10, w: w6, c: m.$2)),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  _smallBtn(m.$3, icon: m.$4, bg: m.$5, fg: m.$6, size: 11, onTap: () {
                    if (st != 'auto') return toast(st == 'nudged' ? 'One nudge a day keeps buyers happy · try again tomorrow' : (st == 'optout' ? 'This buyer asked not to be reminded' : 'Already paid'));
                    if (offline) return toast('You’re offline · nudge queued and sends when you’re back');
                    if (noWa) return toast('WhatsApp isn’t installed · reminder sent by SMS instead');
                    set(() => leads = {...leads, l.$1: 'nudged'});
                    toast('Reminder sent to ${l.$2} with their saved checkout link');
                  }),
                ]));
              }),
            _rules([_info('Their price and cart are saved for 48 hours, so they can finish in one tap.'), _ok('Buyers never see your phone number. Messages go through Cleer.'), _warn('Buyers who turn off reminders are never messaged again.')]),
          ],
        ),
      ];

  // ---------------------------------------------------------------- Share
  List<Widget> _shareSection() {
    final p = _grow[shareP];
    final link = 'cleer.ng/tunde/${p.$6}';
    void share(String app) {
      if (offline) return toast('Saved to your phone · we’ll post it when you’re back online');
      if (app == 'wa' && noWa) return toast('WhatsApp isn’t installed · link copied instead');
      toast(app == 'wa' ? 'Opening WhatsApp Status with your card…' : (app == 'ig' ? 'Opening Instagram Story with your card…' : '$link copied'));
    }

    final live = 6 - stock.where((n) => n == 0).length;
    final sync = noWa
        ? (PhosphorIconsFill.warningCircle, SC.amber, 'WhatsApp Business not found', 'Install it to sync your catalogue')
        : offline
            ? (PhosphorIconsFill.wifiSlash, SC.amber, 'Waiting for connection', 'Last synced 2h ago · 5 products')
            : (PhosphorIconsFill.checkCircle, SC.green, '$live products synced', synced ? 'Synced just now' : 'Synced 2h ago · sold-out items removed');
    return [
      _sectionCard(icon: PhosphorIconsBold.shareNetwork, title: 'Share kit', sub: 'Ready-made Status and Story cards. Every card carries your price, Verified badge and a safe cleer.ng link.', children: [
        _chipWrap([for (final (i, g) in _grow.indexed) if (stock[i] > 0) _chip(_short(g.$1), shareP == i, () => set(() => shareP = i))]),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              width: 136,
              height: 242,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(14)),
              child: Stack(fit: StackFit.expand, children: [
                Opacity(opacity: .35, child: Image.asset('assets/images/store_header.jpg', fit: BoxFit.cover)),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 9, color: AppColors.onHero),
                      const SizedBox(width: 3),
                      Text('Tunde’s Gadgets', style: pt(9, w: w6, c: AppColors.onHero)),
                    ]),
                    const SizedBox(height: 6),
                    Expanded(child: Container(decoration: BoxDecoration(color: p.$4, borderRadius: BorderRadius.circular(10)), child: Center(child: PhosphorIcon(p.$3, size: 40, color: p.$5)))),
                    const SizedBox(height: 6),
                    Text(p.$1, style: pt(11, w: w6, c: AppColors.onHero, h: 1.25)),
                    const SizedBox(height: 6),
                    Text(naira(p.$2), style: pt(14, w: w7, c: AppColors.onHero)),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                      decoration: BoxDecoration(color: AppColors.onHeroTile, borderRadius: BorderRadius.circular(6)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 8, color: AppColors.onHero),
                        const SizedBox(width: 3),
                        Text('Protected by Cleer', style: pt(8, w: w6, c: AppColors.onHero)),
                      ]),
                    ),
                    const SizedBox(height: 6),
                    Text(link, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(8, c: AppColors.onHeroSoft)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _caps('Format'),
                for (final (k, t, icon) in [('status', 'WhatsApp Status', PhosphorIconsFill.whatsappLogo), ('story', 'Instagram Story', PhosphorIconsBold.instagramLogo), ('square', 'Square post', PhosphorIconsBold.square)]) ...[
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () => set(() => gFmt = k),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: gFmt == k ? AppColors.brandDeep : SC.chipLine, width: 1.5)),
                      child: Row(children: [
                        PhosphorIcon(icon, size: 16, color: SC.navy),
                        const SizedBox(width: 8),
                        Expanded(child: Text(t, style: pt(12, w: w6, c: SC.ink))),
                        PhosphorIcon(gFmt == k ? PhosphorIconsFill.radioButton : PhosphorIconsRegular.circle, size: 16, color: gFmt == k ? AppColors.brandDeep : SC.grey2),
                      ]),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(stock[shareP] == 0 ? 'This item is out of stock. Restock it before sharing.' : 'The link opens your product with Cleer protection. Fake copies of your card won’t pass “Verify a link”.', style: pt(10, c: SC.grey, h: 1.4)),
              ]),
            ),
          ]),
        ),
        Row(children: [
          Expanded(child: _solidButton('WhatsApp Status', icon: PhosphorIconsFill.whatsappLogo, bg: SC.wa, fg: SC.greenInk, onTap: () => share('wa'))),
          const SizedBox(width: 8),
          Expanded(child: _solidButton('Instagram Story', icon: PhosphorIconsBold.instagramLogo, onTap: () => share('ig'))),
        ]),
        _solidButton('Copy product link', icon: PhosphorIconsBold.linkSimple, bg: Colors.white, fg: SC.navy, border: AppColors.brandLine, onTap: () => share('copy')),
      ]),
      _sectionCard(icon: PhosphorIconsFill.whatsappLogo, title: 'WhatsApp catalogue', sub: 'Your products appear in your WhatsApp Business catalogue. Buyers tap Order and get a chat with a safe pay link.', children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: SC.page, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            PhosphorIcon(sync.$1, size: 18, color: sync.$2),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(sync.$3, style: pt(12, w: w6, c: SC.ink)),
                const SizedBox(height: 1),
                Text(sync.$4, style: pt(11, c: SC.grey)),
              ]),
            ),
            GestureDetector(
              onTap: () {
                if (noWa) return toast('Install WhatsApp Business to sync your catalogue');
                if (offline) return toast('You’re offline · we’ll sync when you’re back');
                set(() => synced = true);
                toast('Catalogue synced');
              },
              child: Text('Sync now', style: pt(12, w: w6, c: AppColors.brandDeep)),
            ),
          ]),
        ),
        _toggleRow('“Order on WhatsApp” button', 'Shows on your storefront and every product', waBtn, () => set(() => waBtn = !waBtn)),
        if (waBtn)
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _caps('What the buyer sends you'),
            const SizedBox(height: 6),
            Container(
              margin: const EdgeInsets.only(left: 52),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: const BoxDecoration(color: AppColors.whatsappBubble, borderRadius: BorderRadius.only(topLeft: Radius.circular(12), topRight: Radius.circular(12), bottomLeft: Radius.circular(12), bottomRight: Radius.circular(4))),
              child: Text.rich(TextSpan(style: pt(12, c: SC.ink, h: 1.45), children: [
                const TextSpan(text: 'Hi Tunde, I want the '),
                TextSpan(text: p.$1, style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: ' · ${naira(p.$2)}. Is it available? '),
                TextSpan(text: link, style: const TextStyle(color: SC.greenDark, fontWeight: FontWeight.w600)),
              ])),
            ),
            const SizedBox(height: 6),
            Text('You reply. The buyer pays through the link, and the money is held safely.', textAlign: TextAlign.right, style: pt(10, c: SC.grey)),
          ]),
        _rules([_ok('Sold-out items are removed from your catalogue automatically.'), _info('No WhatsApp on the buyer’s phone? The button opens the product page instead.'), _warn('Only send buyers cleer.ng links. Never share your account number in chat.')]),
      ]),
    ];
  }

  // ---------------------------------------------------------------- Offers
  List<Widget> _offersSection() {
    final p = _grow[dropP];
    final price = (p.$2 * (100 - dropPct) / 100 / 100).round() * 100;
    final chargerOut = stock[5] == 0, pods = stock[4] >= 2;
    final bundles = [
      ('iPhone 15 Pro Max + 20W charger', 'Save ₦5,000 · ₦1,163,500', chargerOut ? 'Paused · charger is out of stock' : 'Live · 3 sold', chargerOut ? SC.amber : SC.greenDark, chargerOut ? 'Restock' : 'Edit', chargerOut),
      ('Buy 2 AirPods Pro 2, save ₦10,000', '₦360,000 for two', pods ? 'Live · 1 sold' : 'Paused · needs 2 in stock', pods ? SC.greenDark : SC.amber, 'Edit', false),
    ];
    return [
      _sectionCard(icon: PhosphorIconsBold.timer, title: 'Price drop', sub: 'A real, time-limited discount. Buyers see the old price and a live countdown.', children: [
        if (lowTrust)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: SC.redBg, borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const PhosphorIcon(PhosphorIconsFill.lockKey, size: 16, color: SC.red),
              const SizedBox(width: 8),
              Expanded(child: Text('Price drops unlock at trust 70. Yours is 64. Finish 2 more sales without disputes to get there.', style: pt(12, c: SC.redInk, h: 1.45))),
            ]),
          )
        else ...[
          _caps('Product'),
          _chipWrap([for (final (i, g) in _grow.indexed) if (stock[i] > 0) _chip(_short(g.$1), dropP == i, () => set(() => dropP = i))]),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_caps('Discount'), const SizedBox(height: 6), _chipWrap([for (final n in [5, 10, 15, 20]) _chip('$n%', dropPct == n, () => set(() => dropPct = n))])])),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_caps('Runs for'), const SizedBox(height: 6), _chipWrap([for (final n in [24, 48, 72]) _chip('${n}h', dropH == n, () => set(() => dropH = n))])])),
          ]),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: SC.greenBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: SC.greenLine)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(naira(p.$2), style: pt(11, c: SC.grey2).copyWith(decoration: TextDecoration.lineThrough)),
                  const SizedBox(height: 1),
                  Text(naira(price), style: pt(16, w: w7, c: SC.navy)),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: SC.redBg, borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const PhosphorIcon(PhosphorIconsBold.clock, size: 11, color: SC.red),
                  const SizedBox(width: 4),
                  Text(dropOn ? '${dropH - 1}h 59m left' : '${dropH}h', style: pt(11, w: w6, c: SC.red)),
                ]),
              ),
            ]),
          ),
          _solidButton(dropOn ? 'End price drop now' : 'Start $dropPct% off for ${dropH}h', onTap: () {
            if (offline) return toast('You’re offline · try again when connected');
            final was = dropOn;
            set(() => dropOn = !dropOn);
            toast(was ? 'Price drop ended · back to ${naira(p.$2)}' : 'Price drop live on ${p.$1}');
          }),
          _rules([_ok('The countdown is real. It can’t be reset or extended once it starts.'), _info('One price drop per product every 14 days, so buyers can trust it.'), _ok('If it ends while someone is checking out, they keep the lower price for 30 minutes.'), _warn('You can’t raise the price just before a drop. We compare with your last 30 days.')]),
        ],
      ]),
      _sectionCard(icon: PhosphorIconsBold.stack, title: 'Bundles', sub: 'Sell more per order. Bundles pause on their own if any item sells out.', children: [
        for (final b in bundles)
          _divided(Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(b.$1, style: pt(13, w: w6, c: SC.ink)),
                const SizedBox(height: 2),
                Text(b.$2, style: pt(11, c: SC.grey)),
                const SizedBox(height: 2),
                Text(b.$3, style: pt(10, w: w6, c: b.$4)),
              ]),
            ),
            const SizedBox(width: 10),
            GestureDetector(onTap: () => b.$6 ? set(() => gSec = 'listings') : toast('Bundle editor opened'), child: Text(b.$5, style: pt(12, w: w6, c: AppColors.brandDeep))),
          ])),
        _solidButton('Create a bundle', icon: PhosphorIconsBold.plus, bg: Colors.white, fg: SC.navy, border: AppColors.brandLine, onTap: () => toast('Pick 2–4 products and a saving')),
      ]),
      _sectionCard(icon: PhosphorIconsBold.ticket, title: 'Promo codes & repeat buyers', sub: 'Reward people who come back. The discount comes off your payout.', children: [
        _toggleRow('TUNDE5K · ₦5,000 off', 'Orders over ₦100,000 · ${promo ? '7 of 50 used' : 'Paused'}', promo, () => set(() => promo = !promo)),
        _toggleRow('Repeat buyers get 5% off', 'Applied automatically on their 2nd order', repeat, () => set(() => repeat = !repeat)),
        _rules([_ok('One use per buyer, tied to their NIN or BVN, so new accounts can’t reuse a code.'), _info('Minimum order applies after discount. Codes can’t be stacked with a price drop.'), _warn('Codes shared on coupon sites? Pause them here at any time.')]),
      ]),
    ];
  }

  // ---------------------------------------------------------------- Pay small-small
  List<Widget> _depositSection() {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final dueDate = DateTime(2026, 11, 4 + depDays);
    Widget box(String k, String v) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(k, style: pt(10, c: SC.grey)), const SizedBox(height: 1), Text(v, style: pt(14, w: w7, c: SC.navy))]),
          ),
        );
    const plans = [
      ('Amaka E.', 'MacBook Air M2', .3, 'On track', SC.greenDark, SC.greenBg, '₦405,000 of ₦1,350,000 · due 12 Nov · reminder sent'),
      ('Yusuf B.', 'iPhone 15 Pro Max', .5, 'Overdue', SC.red, SC.redBg, '₦575,000 of ₦1,150,000 · was due 2 Nov · final reminder sent · refunds 5 Nov if unpaid'),
    ];
    return [
      _sectionCard(icon: PhosphorIconsBold.coins, title: 'Pay small-small', sub: 'Buyers pay a deposit now and the balance later. Both stay held safely. You ship once it’s fully paid.', children: [
        _toggleRow('Allow deposits', 'On items over ₦100,000', depOn, () => set(() => depOn = !depOn)),
        if (depOn) ...[
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_caps('Minimum deposit'), const SizedBox(height: 6), _chipWrap([for (final n in [20, 30, 50, 70]) _chip('$n%', depPct == n, () => set(() => depPct = n))])]),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_caps('Balance due within'), const SizedBox(height: 6), _chipWrap([for (final n in [7, 14, 30]) _chip('$n days', depDays == n, () => set(() => depDays = n))])]),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: SC.blueBg, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Example · iPhone 15 Pro Max · ₦1,150,000', style: pt(11, w: w6, c: SC.blueInk)),
              const SizedBox(height: 6),
              Row(children: [box('Today', naira(1150000 * depPct / 100)), const SizedBox(width: 8), box('By ${dueDate.day} ${months[dueDate.month - 1]}', naira(1150000 * (100 - depPct) / 100))]),
            ]),
          ),
          _caps('What happens when'),
          _rules([
            _ok('Deposit and balance both are held safely. You ship once the balance is in.'),
            _info('Reminders by WhatsApp and SMS 3 days and 1 day before the due date.'),
            _warn('Balance not paid by the due date: one last reminder, then the deposit is refunded to the buyer and the item goes back in stock.'),
            _ok('You don’t deliver after it’s fully paid: the buyer gets everything back.'),
            _info('The item is reserved for the buyer while they pay, so stock shows one less.'),
          ]),
          _caps('Active plans'),
          for (final p in plans)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: SC.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${p.$1} · ${p.$2}', style: pt(13, w: w6, c: SC.ink))),
                  Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: p.$6, borderRadius: BorderRadius.circular(6)), child: Text(p.$4, style: pt(10, w: w6, c: p.$5))),
                ]),
                const SizedBox(height: 6),
                ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: p.$3, minHeight: 6, backgroundColor: SC.hair, valueColor: const AlwaysStoppedAnimation(SC.green))),
                const SizedBox(height: 6),
                Text(p.$7, style: pt(11, c: SC.grey)),
              ]),
            ),
        ],
      ]),
    ];
  }

  // ---------------------------------------------------------------- Listings
  List<Widget> _listingsSection() {
    void mod(int i, int d) => set(() => stock = [for (final (j, n) in stock.indexed) j == i ? (n + d).clamp(0, 9999) : n]);
    final vidDefs = [
      ('iPhone 15 Pro Max', 'Unboxing · 0:24 · 6.1 MB', 'done', ''),
      ('MacBook Air M2', vids.contains('mba') ? '1:12 · 86 MB → trimmed to 0:30 · compressed to 8.4 MB' : 'No video yet · laptops with video sell 32% faster', vids.contains('mba') ? 'done' : 'none', 'mba'),
      ('AirPods Pro 2', vids.contains('air') ? 'Uploading 64% · will finish on Wi-Fi' : 'No video yet', vids.contains('air') ? 'up' : 'none', 'air'),
    ];
    const qa = [
      ('a1', 'Bola T.', 'iPhone 15 Pro Max', 'Is it factory unlocked, and can I check the IMEI before paying?', 'Yes, factory unlocked. The IMEI is on the listing and you can check it at pickup before releasing payment.'),
      ('a2', 'Segun K.', 'MacBook Air M2', 'Battery cycle count? And do you deliver to Ibadan?', 'Cycle count is 84. Yes, by GIG to Ibadan in 1–2 days, tracked.'),
      ('x', 'Unknown', 'AirPods Pro 2', '', ''),
    ];
    Widget step(IconData icon, VoidCallback onTap) => GestureDetector(onTap: onTap, child: SizedBox(width: 26, height: 26, child: Center(child: PhosphorIcon(icon, size: 12, color: SC.text))));
    return [
      _sectionCard(icon: PhosphorIconsBold.package, title: 'Stock & waitlist', sub: '“Only X left” shows to buyers only when it’s true. Sold-out items hide and collect a waitlist.', children: [
        for (final (i, g) in _grow.indexed)
          Builder(builder: (_) {
            final n = stock[i], oos = n == 0, low = n > 0 && n <= 3, wait = i == 5 ? 12 : 3;
            return _divided(Row(children: [
              Container(width: 32, height: 32, decoration: BoxDecoration(color: g.$4, borderRadius: BorderRadius.circular(9)), child: Center(child: PhosphorIcon(g.$3, size: 17, color: g.$5))),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(g.$1, style: pt(12, w: w6, c: SC.ink)),
                  const SizedBox(height: 1),
                  Text(oos ? 'Sold out · hidden from shop · $wait on waitlist' : (low ? 'Buyers see “Only $n left”' : '$n in stock'), style: pt(10, w: w6, c: oos ? SC.red : (low ? SC.amber : SC.grey))),
                ]),
              ),
              if (oos) ...[
                const SizedBox(width: 6),
                _smallBtn('Restock & notify $wait', height: 28, size: 11, onTap: () {
                  mod(i, 5);
                  toast('$wait people on the waitlist were told it’s back');
                }),
              ],
              const SizedBox(width: 6),
              Container(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: SC.chipLine)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  step(PhosphorIconsBold.minus, () => mod(i, -1)),
                  SizedBox(width: 22, child: Text('$n', textAlign: TextAlign.center, style: pt(13, w: w6, c: SC.ink))),
                  step(PhosphorIconsBold.plus, () => mod(i, 1)),
                ]),
              ),
            ]));
          }),
      ]),
      _sectionCard(icon: PhosphorIconsBold.videoCamera, title: 'Product videos', sub: 'Listings with a short video get about 32% more views. Up to 30 seconds; large files are compressed for you.', children: [
        for (final v in vidDefs)
          _divided(Row(children: [
            PhosphorIcon(v.$3 == 'done' ? PhosphorIconsFill.playCircle : (v.$3 == 'up' ? PhosphorIconsBold.cloudArrowUp : PhosphorIconsBold.videoCameraSlash), size: 20, color: v.$3 == 'done' ? SC.green : (v.$3 == 'up' ? SC.blue : SC.grey2)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.$1, style: pt(12, w: w6, c: SC.ink)),
                const SizedBox(height: 1),
                Text(v.$2, style: pt(10, c: SC.grey, h: 1.4)),
              ]),
            ),
            if (v.$3 == 'none') ...[
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () {
                  set(() => vids = {...vids, v.$4});
                  toast(offline && v.$4 == 'air' ? 'Saved · uploads when you’re back on Wi-Fi' : (v.$4 == 'mba' ? 'Too long and too large · trimmed to 30s and compressed for you' : 'Video added'));
                },
                child: Text('Add video', style: pt(12, w: w6, c: AppColors.brandDeep)),
              ),
            ],
          ])),
      ]),
      _sectionCard(icon: PhosphorIconsBold.chatsCircle, title: 'Questions on your listings', sub: 'Answers show publicly on the product, so the next buyer doesn’t have to ask.', children: [
        for (final q in qa)
          Builder(builder: (_) {
            final spam = q.$1 == 'x', done = answered.contains(q.$1);
            return _divided(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${q.$2} · ${q.$3}', style: pt(11, c: SC.grey))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: spam ? SC.redBg : (done ? SC.greenBg : SC.amberBg), borderRadius: BorderRadius.circular(6)),
                  child: Text(spam ? 'Auto-hidden' : (done ? 'Answered' : 'Waiting'), style: pt(10, w: w6, c: spam ? SC.red : (done ? SC.greenDark : SC.brown))),
                ),
              ]),
              const SizedBox(height: 6),
              Text(spam ? 'Question hidden' : q.$4, style: pt(13, c: spam ? SC.grey2 : SC.ink, h: 1.4)),
              if (done && !spam) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  decoration: BoxDecoration(color: AppColors.green050, borderRadius: BorderRadius.circular(8)),
                  child: Text(q.$5, style: pt(12, c: SC.greenText, h: 1.4)),
                ),
              ],
              if (spam) ...[const SizedBox(height: 6), Text('It contained a phone number and asked to deal off Cleer. Off-platform deals aren’t protected, so we hid it.', style: pt(11, c: SC.redInk, h: 1.4))],
              if (!spam && !done) ...[
                const SizedBox(height: 6),
                _smallBtn('Answer publicly', icon: PhosphorIconsBold.arrowBendUpLeft, height: 28, size: 11, onTap: () {
                  set(() => answered = {...answered, q.$1});
                  toast('Answer posted on the product');
                }),
              ],
            ]));
          }),
      ]),
    ];
  }

  // ---------------------------------------------------------------- Boost
  List<Widget> _boostSection() {
    final est = {3: '2,400–3,100', 7: '5,500–7,200', 14: '10,800–13,900'}[boostD]!;
    Widget stat(String k, String v) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: SC.page, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(k, style: pt(10, c: SC.grey)), const SizedBox(height: 1), Text(v, style: pt(15, w: w7, c: SC.navy))]),
          ),
        );
    return [
      _sectionCard(icon: PhosphorIconsBold.rocketLaunch, title: 'Boost on Cleer search', sub: 'Show a product at the top of Cleer search and category pages. Boosted items are labelled “Sponsored”.', children: [
        if (lowTrust)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: SC.redBg, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [const PhosphorIcon(PhosphorIconsFill.lockKey, size: 14, color: SC.red), const SizedBox(width: 6), Text('Boost unlocks at trust 70', style: pt(13, w: w6, c: SC.redInk))]),
              const SizedBox(height: 6),
              Text('Yours is 64. We only promote shops buyers can rely on. Reply within an hour, ship on time and avoid disputes to raise it.', style: pt(12, c: SC.redInk, h: 1.45)),
              const SizedBox(height: 6),
              GestureDetector(onTap: () => toast('Trust goes up with completed sales, fast replies and no lost disputes.'), child: Text('See how trust is worked out', style: pt(12, w: w6, c: SC.red).copyWith(decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted))),
            ]),
          )
        else ...[
          if (boosting)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: SC.greenBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: SC.greenLine)),
              child: Row(children: [
                const PhosphorIcon(PhosphorIconsFill.rocketLaunch, size: 20, color: SC.green),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${_grow[boostLiveP].$1} is boosted', style: pt(13, w: w6, c: SC.greenInk)),
                    const SizedBox(height: 1),
                    Text('${boostLiveD - 1}d 23h left · 186 extra views so far', style: pt(11, c: AppColors.green800)),
                  ]),
                ),
                GestureDetector(
                  onTap: () {
                    set(() => boosting = false);
                    toast('Boost stopped · unused days refunded to your wallet');
                  },
                  child: Text('Stop', style: pt(12, w: w6, c: SC.red)),
                ),
              ]),
            ),
          _caps('Product'),
          _chipWrap([for (final (i, g) in _grow.indexed) if (stock[i] > 0) _chip(_short(g.$1), boostP == i, () => set(() => boostP = i))]),
          _caps('How long'),
          _chipWrap([for (final n in [3, 7, 14]) _chip('$n days', boostD == n, () => set(() => boostD = n))]),
          Row(children: [stat('Estimated extra views', est), const SizedBox(width: 8), stat('Cost · Silver seller', '${naira(500 * boostD)} · ₦500/day')]),
          _solidButton(boosting ? 'Boost another product · ${naira(500 * boostD)}' : 'Boost for ${naira(500 * boostD)} from wallet', bg: SC.mint, fg: SC.greenInk, onTap: () {
            if (offline) return toast('You’re offline · try again when connected');
            if (stock[boostP] == 0) return toast('Out of stock · restock before boosting');
            set(() {
              boosting = true;
              boostLiveP = boostP;
              boostLiveD = boostD;
            });
            toast('${_grow[boostP].$1} boosted for $boostD days');
          }),
        ],
        _rules([_ok('Free for Gold sellers. Silver and Bronze pay ₦500 a day from their wallet.'), _info('Boosts pause on their own if the item sells out, and unused days are refunded.'), _warn('Needs trust 70+. A lost dispute pauses all boosts until Cleer reviews it.')]),
      ]),
    ];
  }
}
