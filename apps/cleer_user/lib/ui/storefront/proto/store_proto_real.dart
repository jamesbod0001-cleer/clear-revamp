part of 'store_proto_screen.dart';

/// What the shop card at the top shows.
class StoreHead {
  const StoreHead(this.name, this.initials, this.link, this.subtitle, this.verified, this.badges, this.stats, {this.sample = false});
  final String name, initials, link, subtitle;
  final bool verified, sample;
  final List<(IconData, String, Color, Color)> badges;
  final List<(String, String)> stats;
}

final _realFunnelProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  final r = await ref.watch(storefrontRepositoryProvider).action('storefrontSalesFunnel');
  return r.fold((m) => m, (_) => null);
});

/// The signed-in seller's own shop, in the prototype's layout. Every figure comes from their real data;
/// a figure Cleer does not record (on-time rate, reply time, per-item views) is left out rather than invented.
extension _RealStore on StoreProtoState {
  void _shareStore(String link) {
    if (ref.read(guestModeProvider)) {
      toast('$link copied');
      return;
    }
    SharePlus.instance.share(ShareParams(text: 'Shop with me safely on Cleer: $link'));
  }

  Future<bool> _act(String action, Map<String, dynamic> payload, [String? ok]) async {
    final r = await ref.read(storefrontRepositoryProvider).action(action, payload);
    return r.fold((_) {
      if (mounted) {
        ref.invalidate(myStorefrontProvider);
        if (ok != null) toast(ok);
      }
      return true;
    }, (f) {
      if (mounted) {
        ref.invalidate(myStorefrontProvider);
        toast(failureText(f));
      }
      return false;
    });
  }

  Widget _shell(List<Widget> children, {Widget? bottom}) => Scaffold(
        backgroundColor: SC.page,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(children: [
              Expanded(child: ListView(padding: EdgeInsets.zero, children: children)),
              ?bottom,
            ]),
          ),
        ),
      );

  Widget _plainTop(String title) => Padding(
        padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, 0),
        child: Row(children: [
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: SC.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).maybePop(),
              child: const SizedBox(width: 40, height: 40, child: Center(child: PhosphorIcon(PhosphorIconsRegular.arrowLeft, size: 20, color: SC.ink))),
            ),
          ),
          const SizedBox(width: 12),
          Text(title, style: pt(20, w: w6, c: SC.ink, ls: -.01)),
        ]),
      );

  Widget _realPage() {
    final storeA = ref.watch(myStorefrontProvider);
    if (!storeA.hasValue) {
      return _shell([
        _plainTop('My storefront'),
        Padding(
          padding: const EdgeInsets.all(40),
          child: Center(
            child: storeA.hasError
                ? Column(children: [
                    Text(failureText(storeA.error!), textAlign: TextAlign.center, style: pt(13, c: SC.grey)),
                    const SizedBox(height: 12),
                    _solidButton('Try again', onTap: () => ref.invalidate(myStorefrontProvider)),
                  ])
                : const CircularProgressIndicator(),
          ),
        ),
      ]);
    }
    final s = storeA.value;
    if (s == null) return _realNoStore();
    final profile = ref.watch(sellerProfileProvider(s.handle)).value ?? const SellerProfile();
    final funnel = ref.watch(_realFunnelProvider).value;
    final live = s.status == 'LIVE';
    final showTab = tab == 'grow' && !owner ? 'shop' : tab;
    final rating = profile.reviewCount == 0 || profile.average == null ? '—' : '${profile.average!.toStringAsFixed(1)}★';
    final head = StoreHead(
      s.name,
      storeInitials(s.name),
      s.url.replaceFirst(RegExp(r'^https?://'), ''),
      [if ((s.bio ?? '').trim().isNotEmpty) s.bio!.trim().split('\n').first, if ((s.city ?? '').trim().isNotEmpty) s.city!.trim()].join(' · '),
      profile.verified,
      [
        if (profile.verified) (PhosphorIconsFill.sealCheck, 'ID verified', SC.greenBg, SC.greenDark),
        if (s.isRegisteredBusiness) (PhosphorIconsFill.buildings, 'CAC registered', SC.blueBg, SC.navy),
        if (profile.trust != null)
          (PhosphorIconsFill.shootingStar, 'Trust ${profile.trust}', profile.trust! < 60 ? SC.redBg : const Color(0xFFF1F4FF), profile.trust! < 60 ? SC.red : const Color(0xFF3B2FA8)),
        (PhosphorIconsFill.medal, levelName(profile.completed), SC.soft, const Color(0xFF2E342E)),
      ],
      [('${profile.completed}', 'Sales'), (rating, 'Rating'), ('${profile.lostDisputes ?? 0}', 'Disputes lost')],
    );
    final visible = s.listings.where((l) => l.active && (l.stock == null || l.stock! > 0)).toList();
    return _shell([
      _header(head),
      if (!live) _realStatusNote(s),
      _card(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        color: SC.greenBg,
        border: SC.greenLine,
        radius: 14,
        child: Row(children: [
          const PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 20, color: SC.green),
          const SizedBox(width: 10),
          Expanded(child: Text('Pay into Cleer escrow. The seller only gets paid after you confirm delivery.', style: pt(12, c: SC.greenText, h: 1.4))),
        ]),
      ),
      if (owner) _realWeek(s, funnel),
      if (owner) _realQuestions(),
      _realTabs(showTab, owner ? s.listings.length : visible.length, profile.reviewCount),
      if (showTab == 'shop') _realShop(s, owner ? s.listings : visible),
      if (showTab == 'reviews') _realReviews(profile),
      if (showTab == 'about') _realAbout(s, profile),
      if (showTab == 'grow') Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: StoreGrowTab(store: s, profile: profile, funnel: funnel, act: _act)),
      SizedBox(height: owner ? 28 : 16),
    ]);
  }

  Widget _realNoStore() {
    final elig = ref.watch(storefrontEligibilityProvider);
    final hasBank = ref.watch(userPayoutDestinationsProvider).value?.isNotEmpty ?? true;
    final e = elig.value;
    if (e == null) return _shell([_plainTop('My storefront'), const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))]);
    // Eligible sellers create their shop through the existing, server-checked flow.
    if (e.eligible && hasBank) return const MyStorefrontScreen();
    return _shell([
      _plainTop('My storefront'),
      _lockedOwner([
        ('ID & selfie verified', 'NIN or BVN · one real, accountable person behind the shop', e.ninVerified),
        ('5+ completed transactions', '${e.completedCount.clamp(0, 5)} of 5 done', e.completedCount >= 5),
        ('Trust score 60 or higher', 'Yours: ${e.trustScore}', e.trustScore >= 60),
        ('No lost disputes in 90 days', e.lostDisputes == 0 ? 'Clean record' : 'Disputes lost: ${e.lostDisputes}', e.lostDisputes == 0),
        ('Payout bank in your name', hasBank ? 'Matched to your ID' : 'Add one that matches your ID', hasBank),
      ]),
    ]);
  }

  /// Owner only: pay for a 7-day boost from the rewards balance, after showing the price and balance.
  Future<void> _boost(StoreListing l) async {
    final info = (await ref.read(storefrontRepositoryProvider).action('boostInfo')).getOrNull();
    if (!mounted || info == null) return;
    final price = (info['price'] as num?)?.toDouble() ?? 2000, balance = (info['balance'] as num?)?.toDouble() ?? 0, days = info['days'] ?? 7;
    final enough = balance >= price;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Boost ${l.title}'),
        content: Text(enough
            ? 'Show it first in Find a product for $days days, marked Sponsored, to buyers already searching for it. ${naira(price)} comes from your Cleer rewards balance (${naira(balance)}).'
            : 'A boost costs ${naira(price)} from your Cleer rewards balance. You have ${naira(balance)}. Earn more by referring friends.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(enough ? 'Not now' : 'OK')),
          if (enough) FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => Navigator.pop(c, true), child: Text('Pay ${naira(price)}')),
        ],
      ),
    );
    if (go == true) await _act('boostListing', {'listingId': l.id}, 'Boosted for $days days');
  }

  /// Owner only: questions buyers asked on listings, with how many still need an answer.
  Widget _realQuestions() {
    final rows = ref.watch(sellerQuestionsProvider(null)).value ?? const [];
    final open = rows.where((q) => q.answer == null).length;
    return GestureDetector(
      onTap: () => CustomBottomSheet.show(
        context: context,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr.qaInboxTitle, style: pt(17, w: FontWeight.w600)),
              const SizedBox(height: 12),
              const Flexible(child: SingleChildScrollView(child: SellerQuestionsList())),
            ]),
          ),
        ),
      ),
      child: _card(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        radius: 14,
        child: Row(children: [
          const PhosphorIcon(PhosphorIconsFill.chatsCircle, size: 20, color: SC.navy),
          const SizedBox(width: 10),
          Expanded(child: Text(tr.qaInboxTitle, style: pt(13, w: FontWeight.w600))),
          Text(open > 0 ? tr.qaInboxRow(open) : tr.qaInboxAllAnswered, style: pt(12, w: FontWeight.w600, c: open > 0 ? const Color(0xFFB86E00) : SC.green)),
          const SizedBox(width: 4),
          const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: Color(0xFF8A8F8A)),
        ]),
      ),
    );
  }

  Widget _realStatusNote(Storefront s) {
    final suspended = s.status == 'SUSPENDED';
    return _card(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      color: SC.redBg,
      border: SC.redLine,
      radius: 14,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const PhosphorIcon(PhosphorIconsFill.pauseCircle, size: 20, color: SC.red),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              suspended
                  ? 'Storefront suspended by Cleer. Buyers can’t see it. Contact support to find out why. Payment links still work.'
                  : 'Storefront not live. Buyers can’t see it yet. Payment links still work.',
              style: pt(12, c: SC.redInk, h: 1.45),
            ),
          ),
        ]),
        if (!suspended) ...[
          const SizedBox(height: 10),
          _solidButton('Go live', height: 38, radius: 10, onTap: () => _act('setStatus', {'status': 'LIVE'}, 'Your storefront is live')),
        ],
      ]),
    );
  }

  Widget _realWeek(Storefront s, Map<String, dynamic>? funnel) {
    String n(Object? v) => v is num ? '${v.toInt()}' : '—';
    return _card(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text('Last 30 days', style: pt(13, w: w6, c: SC.ink))),
          if (s.isLive) GestureDetector(onTap: () => _act('setStatus', {'status': 'PAUSED'}, 'Storefront paused'), child: Text('Pause shop', style: pt(11, w: w6, c: SC.blue))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          for (final (i, w) in [('${s.views}', 'Store views · all time'), (n(funnel?['checkouts']), 'Checkouts started'), (n(funnel?['funded']), 'Paid into escrow')].indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: SC.page, borderRadius: BorderRadius.circular(10)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(w.$1, style: pt(15, w: w6, c: SC.navy)),
                  const SizedBox(height: 1),
                  Text(w.$2, maxLines: 2, style: pt(10, c: SC.grey)),
                ]),
              ),
            ),
          ],
        ]),
      ]),
    );
  }

  Widget _realTabs(String current, int shopCount, int reviewCount) {
    final items = [('shop', 'Shop', '$shopCount'), ('reviews', 'Reviews', reviewCount == 0 ? '' : '$reviewCount'), ('about', 'About', ''), if (owner) ('grow', 'Grow', '')];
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
                  boxShadow: current == t.$1 ? const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))] : null,
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(t.$2, style: pt(13, w: w6, c: current == t.$1 ? SC.navy : SC.grey)),
                  if (t.$3.isNotEmpty) ...[const SizedBox(width: 5), Text(t.$3, style: pt(11, w: w6, c: (current == t.$1 ? SC.navy : SC.grey).withValues(alpha: .6)))],
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _realShop(Storefront s, List<StoreListing> listings) {
    final q = query.text.trim().toLowerCase();
    final shelves = ['All', ...storeShelves(s.listings)];
    final shown = listings.where((l) => (shelf == 'All' || (l.collection ?? '') == shelf) && (q.isEmpty || l.title.toLowerCase().contains(q))).toList();
    void add() => CustomBottomSheet.show(context: context, child: ListingEditorSheet(shelves: storeShelves(s.listings), onSave: (p) => _act('upsertListing', p, 'Product added')));
    final cards = <Widget>[
      if (owner)
        _DashedTile(
          onTap: add,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(width: 44, height: 44, decoration: const BoxDecoration(color: SC.blueBg, shape: BoxShape.circle), child: const Center(child: PhosphorIcon(PhosphorIconsBold.plus, size: 22, color: SC.blue))),
            const SizedBox(height: 6),
            Text('Add product', style: pt(13, w: w6, c: SC.blue)),
            const SizedBox(height: 6),
            Text('Buyers pay into escrow', style: pt(11, c: SC.grey)),
          ]),
        ),
      if (owner && s.listings.where((l) => l.active && l.category == 'physical_goods' && !l.isBundle && l.bookingStartsAt == null && l.preOrderDeliveryDate == null).length >= 2)
        _DashedTile(
          onTap: () => CustomBottomSheet.show(context: context, child: BundleEditorSheet(listings: s.listings, onSaved: () => ref.invalidate(myStorefrontProvider))),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(width: 44, height: 44, decoration: const BoxDecoration(color: SC.greenBg, shape: BoxShape.circle), child: const Center(child: PhosphorIcon(PhosphorIconsBold.stack, size: 22, color: SC.green))),
            const SizedBox(height: 6),
            Text(tr.bundleMake, style: pt(13, w: w6, c: SC.green)),
            const SizedBox(height: 6),
            Text(tr.bundleEditorHelp.split('.').first, textAlign: TextAlign.center, style: pt(11, c: SC.grey)),
          ]),
        ),
      for (final l in shown) _realCard(s, l),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (s.listings.length > 3) ...[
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
                  decoration: InputDecoration(isCollapsed: true, filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, hintText: 'Search this store', hintStyle: pt(14, c: SC.grey)),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 10),
        ],
        if (shelves.length > 2) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final (i, c) in shelves.indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                _pillChip(c, shelf == c, () => set(() => shelf = c), count: '${c == 'All' ? listings.length : listings.where((l) => l.collection == c).length}'),
              ],
            ]),
          ),
          const SizedBox(height: 10),
        ],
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
        if (s.listings.isEmpty && !owner) Padding(padding: const EdgeInsets.all(20), child: Text('No products yet.', textAlign: TextAlign.center, style: pt(13, c: SC.grey))),
        if (shown.isEmpty && s.listings.isNotEmpty) Padding(padding: const EdgeInsets.all(20), child: Text('No products match “${query.text}”.', textAlign: TextAlign.center, style: pt(13, c: SC.grey))),
      ]),
    );
  }

  Widget _realCard(Storefront s, StoreListing l) {
    final now = DateTime.now();
    final price = l.priceAt(now), reduced = price < l.price;
    final oos = l.stock == 0;
    final tag = !l.active ? 'Hidden' : (oos ? 'Out of stock · hidden' : (listingTag(l, now)?.text ?? l.tag ?? ''));
    final low = l.stock != null && l.stock! > 0 && l.stock! <= 3;
    final goods = l.category == 'physical_goods';
    Widget line(IconData icon, String t, Color c, {FontWeight w = w6}) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            PhosphorIcon(icon, size: 10, color: c),
            const SizedBox(width: 4),
            Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(10, w: w, c: c))),
          ]),
        );
    void edit() => l.isBundle
        ? showDialog<void>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text(l.title),
              content: Text(tr.bundleIncludes(BundleView.of(l, s.listings)?.includes ?? '')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Keep')),
                TextButton(onPressed: () { Navigator.pop(c); _act('deleteListing', {'id': l.id}, 'Bundle removed'); }, child: const Text('Remove bundle')),
              ],
            ),
          )
        : CustomBottomSheet.show(context: context, child: ListingEditorSheet(listing: l, shelves: storeShelves(s.listings), onSave: (p) => _act('upsertListing', p, 'Product saved')));
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: SC.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: owner ? edit : () => toast('Buyers order this from your shop link'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 116,
            child: Stack(fit: StackFit.expand, children: [
              if (l.photoKeys.isNotEmpty)
                ClipRect(child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: ProofThumbs(keys: [l.photoKeys.first])))
              else
                Container(color: SC.blueBg, child: Center(child: PhosphorIcon(goods ? PhosphorIconsDuotone.package : PhosphorIconsDuotone.briefcase, size: 44, color: SC.navy))),
              if (tag.isNotEmpty)
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(color: oos || !l.active ? SC.soft : (reduced ? SC.redBg : Colors.white), borderRadius: BorderRadius.circular(20)),
                    child: Text(tag, style: pt(11, w: w6, c: oos || !l.active ? SC.grey : (reduced ? SC.red : SC.navy))),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.title, style: pt(13, w: w6, c: SC.ink)),
                const SizedBox(height: 4),
                Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 6, children: [
                  Text(naira(price), style: pt(15, w: w6, c: SC.navy)),
                  if (reduced) Text(naira(l.price), style: pt(11, c: SC.grey2).copyWith(decoration: TextDecoration.lineThrough)),
                ]),
                if (low && !tag.contains('left')) line(PhosphorIconsFill.package, 'Only ${l.stock} left', SC.red),
                line(PhosphorIconsFill.truck, deliveryLine(l), SC.grey, w: FontWeight.w400),
                const Spacer(),
                if (owner) ...[
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: SC.hair),
                  const SizedBox(height: 8),
                  Row(children: [
                    const PhosphorIcon(PhosphorIconsRegular.shoppingBag, size: 11, color: SC.grey),
                    const SizedBox(width: 6),
                    Text('${l.soldCount} sold', style: pt(10, c: SC.grey)),
                    const Spacer(),
                    if (l.boostedUntil != null && l.boostedUntil!.isAfter(now))
                      Text('Boosted', style: pt(10, w: w6, c: SC.green))
                    else if (l.active && !oos && s.isLive)
                      GestureDetector(onTap: () => _boost(l), child: Text('Boost', style: pt(10, w: w6, c: SC.green))),
                    const SizedBox(width: 10),
                    Text('Edit', style: pt(10, w: w6, c: SC.blue)),
                  ]),
                ] else ...[
                  const SizedBox(height: 8),
                  _solidButton('Buy safely', icon: PhosphorIconsFill.lockSimple, iconColor: SC.mint, fg: Colors.white, height: 32, radius: 9, size: 12, onTap: () => toast('Buyers order this from your shop link')),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _realReviews(SellerProfile p) {
    if (p.reviewCount == 0) {
      return _card(child: Text('No reviews yet. Buyers can rate the shop after a completed deal.', textAlign: TextAlign.center, style: pt(13, c: SC.grey, h: 1.45)));
    }
    return Column(children: [
      _card(
        child: Row(children: [
          Column(children: [
            Text((p.average ?? 0).toStringAsFixed(1), style: pt(34, w: w6, c: SC.navy, h: 1)),
            const SizedBox(height: 2),
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 5; i++) PhosphorIcon(i < (p.average ?? 0).round() ? PhosphorIconsFill.star : PhosphorIconsRegular.star, size: 12, color: SC.star),
            ]),
            const SizedBox(height: 2),
            Text('${p.reviewCount} ${p.reviewCount == 1 ? 'review' : 'reviews'}', style: pt(10, c: SC.grey)),
          ]),
          const SizedBox(width: 16),
          Expanded(
            child: Column(children: [
              for (final (i, c) in p.distribution.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    SizedBox(width: 8, child: Text('${5 - i}', style: pt(10, c: SC.grey))),
                    const SizedBox(width: 6),
                    Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: c / p.reviewCount, minHeight: 6, backgroundColor: SC.hair, valueColor: const AlwaysStoppedAnimation(SC.star)))),
                    const SizedBox(width: 6),
                    SizedBox(width: 16, child: Text('$c', textAlign: TextAlign.right, style: pt(10, c: SC.grey))),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
      for (final (i, r) in p.reviews.indexed)
        _card(
          margin: EdgeInsets.fromLTRB(16, i == 0 ? 10 : 8, 16, 0),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(r.name, style: pt(13, w: w6, c: SC.ink))),
              for (var s = 0; s < 5; s++) PhosphorIcon(s < r.stars ? PhosphorIconsFill.star : PhosphorIconsRegular.star, size: 11, color: SC.star),
            ]),
            if (r.comment.isNotEmpty) ...[const SizedBox(height: 5), Text(r.comment, style: pt(13, c: SC.text, h: 1.45))],
            const SizedBox(height: 5),
            Row(children: [
              const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 11, color: SC.green),
              const SizedBox(width: 4),
              Expanded(child: Text(['Verified purchase via Cleer', if (r.date != null) _monthYear(r.date!)].join(' · '), style: pt(11, c: SC.grey))),
            ]),
          ]),
        ),
    ]);
  }

  String _monthYear(DateTime d) => '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}';

  Widget _realAbout(Storefront s, SellerProfile p) {
    final since = s.createdAt ?? p.memberSince;
    final rows = <(IconData, String, String)>[
      if ((s.deliveryInfo ?? '').isNotEmpty) (PhosphorIconsBold.truck, 'Delivery', s.deliveryInfo!),
      if ((s.returnsInfo ?? '').isNotEmpty) (PhosphorIconsBold.arrowsClockwise, 'Returns', s.returnsInfo!),
      if ((s.hours ?? '').isNotEmpty) (PhosphorIconsBold.clock, 'Hours', s.hours!),
      if ((s.city ?? '').isNotEmpty) (PhosphorIconsBold.mapPin, 'Location', s.city!),
      (PhosphorIconsBold.buildings, 'Business', s.isRegisteredBusiness ? 'Registered business' : 'Individual seller'),
      if (since != null) (PhosphorIconsBold.calendar, 'On Cleer since', _monthYear(since)),
    ];
    return Column(children: [
      if ((s.bio ?? '').trim().isNotEmpty) _card(child: Text(s.bio!.trim(), style: pt(13, c: SC.text, h: 1.55))),
      _card(
        margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final (i, r) in rows.indexed)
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
      if (owner)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: _solidButton('Edit shop details', icon: PhosphorIconsBold.pencilSimple, bg: Colors.white, fg: SC.navy, border: const Color(0xFFC2CBDE), onTap: () => CustomBottomSheet.show(context: context, child: StoreDetailsSheet(store: s, act: _act))),
        ),
    ]);
  }
}
