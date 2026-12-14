import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_chip.dart';
import 'package:cleer/ui/delivery/widgets/parcel_sizes.dart';

/// For a seller: what buyers in their shop's city posted on Find a product ("Wanted"), and their own offers.
/// A seller answers with a price; if the buyer takes it, a deal is made for the buyer to pay into escrow.
/// Neither side sees the other's phone number.
final wantedNearYouProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async =>
    Map<String, dynamic>.from(await runGrowth(ref.read(growthRepositoryProvider), 'wantedNearMe') as Map));

String _naira(num v) => '₦${NumberFormat('#,##0').format(v)}';
const _ink = AppColors.grey1000, _grey = AppColors.grey600;

String _ago(String? iso) {
  final t = DateTime.tryParse(iso ?? '');
  if (t == null) return '';
  final m = DateTime.now().difference(t).inMinutes;
  if (m < 60) return m < 1 ? tr.storeWantedJustNow : tr.storeWantedMinAgo(m);
  final h = m ~/ 60;
  return h < 24 ? tr.storeWantedHoursAgo(h) : tr.storeWantedDaysAgo(h ~/ 24);
}

/// Store-Wanted "Not mine": the posts this seller hid, kept on this phone (memory only where the phone store fails).
class WantedHiddenStore {
  WantedHiddenStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();
  WantedHiddenStore.memory() : _storage = null;
  final FlutterSecureStorage? _storage;
  static const _key = 'wanted_hidden_posts';
  static const _keep = 200;
  Set<String>? _ids;

  Future<Set<String>> load() async {
    if (_ids != null) return _ids!;
    var ids = <String>{};
    try {
      final raw = await _storage?.read(key: _key);
      if (raw != null && raw.isNotEmpty) ids = raw.split(',').where((x) => x.isNotEmpty).toSet();
    } catch (_) {/* memory only */}
    return _ids = ids;
  }

  Future<void> hide(String id) async {
    final ids = await load();
    ids.add(id);
    final kept = ids.length > _keep ? ids.skip(ids.length - _keep).toSet() : ids;
    _ids = kept;
    try {
      await _storage?.write(key: _key, value: kept.join(','));
    } catch (_) {/* memory only */}
  }
}

final wantedHiddenStoreProvider = Provider<WantedHiddenStore>((ref) => WantedHiddenStore());
final wantedHiddenProvider = FutureProvider.autoDispose<Set<String>>((ref) => ref.watch(wantedHiddenStoreProvider).load());

class WantedNearYouScreen extends ConsumerWidget {
  const WantedNearYouScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(wantedNearYouProvider);
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.buy2RemWantedSub), backgroundColor: AppColors.surfaceMuted),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: RefreshIndicator(
              onRefresh: () async => ref.invalidate(wantedNearYouProvider),
              child: data.when(
                loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
                error: (e, _) => ListView(padding: const EdgeInsets.all(24), children: [
                  Text(failureText(e), textAlign: TextAlign.center, style: const TextStyle(color: _grey)),
                  TextButton(onPressed: () => ref.invalidate(wantedNearYouProvider), child: Text(tr.tryAgain)),
                ]),
                data: (d) {
                  final hidden = ref.watch(wantedHiddenProvider).value ?? const <String>{};
                  final posts = [
                    for (final p in d['posts'] as List? ?? const [])
                      if (!hidden.contains((p as Map)['id'])) Map<String, dynamic>.from(p),
                  ];
                  if (d['shopLive'] != true) {
                    return ListView(padding: const EdgeInsets.all(24), children: [
                      Text(tr.openYourCleerShopToSee,
                          style: TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey800)),
                      const SizedBox(height: 16),
                      FilledButton(onPressed: () => StorefrontRoute().push(context), child: Text(tr.openMyShop)),
                    ]);
                  }
                  return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
                    Text(tr.storeWantedIntro, key: const Key('wanted-intro'), style: const TextStyle(fontSize: 13, height: 1.45, color: _grey)),
                    const SizedBox(height: 14),
                    if (posts.isEmpty)
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Text(tr.nothingRightNowWellTellYou, textAlign: TextAlign.center, style: TextStyle(color: _grey)),
                      ),
                    for (final p in posts) _PostCard(post: p),
                    const SizedBox(height: 6),
                    Text(tr.storeWantedPrivacy, key: const Key('wanted-privacy'), style: const TextStyle(fontSize: 12, height: 1.45, color: _grey)),
                  ]);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PostCard extends ConsumerWidget {
  const _PostCard({required this.post});
  final Map<String, dynamic> post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = post['myOffer'] is Map ? Map<String, dynamic>.from(post['myOffer'] as Map) : null;
    final budget = post['budget'];
    final state = mine?['state'];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(post['item'] as String? ?? '', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _ink)),
        const SizedBox(height: 4),
        Row(children: [
          Flexible(
              child: Text([
                if ((post['area'] ?? '').toString().isNotEmpty) '${post['area']}',
                if (post['withinKm'] is num) tr.storeWantedWithinKm((post['withinKm'] as num).toInt()),
                tr.storeWantedAsked(_ago(post['postedAt'] as String?)),
              ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: _grey))),
          if (post['buyerVerified'] == true) ...[
            const SizedBox(width: 4),
            const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 13, color: AppColors.green700),
          ],
        ]),
        if (post['details'] is String && (post['details'] as String).isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(post['details'] as String, style: const TextStyle(fontSize: 13, color: AppColors.grey800)),
        ],
        if (budget is num) ...[
          const SizedBox(height: 4),
          Text(tr.storeWantedUpTo(_naira(budget)), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.grey800)),
        ],
        const SizedBox(height: 10),
        if (state == 'ACCEPTED' && mine?['agreementId'] is String)
          FilledButton(onPressed: () => AgreementDetailsRoute(id: mine!['agreementId'] as String).push(context), child: Text(tr.theyTookYourOfferOpenThe))
        else if (state == 'DECLINED' || state == 'ENDED')
          Text(tr.theBuyerWentWithAnotherOffer, style: TextStyle(fontSize: 13, color: _grey))
        else
          Row(children: [
            if (mine != null)
              Expanded(child: Text(tr.yourOffer('${_naira(mine['price'] as num)}'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.success))),
            if (mine == null)
              Expanded(
                child: OutlinedButton(
                  key: Key('wanted-not-mine-${post['id']}'),
                  onPressed: () async {
                    await ref.read(wantedHiddenStoreProvider).hide('${post['id']}');
                    ref.invalidate(wantedHiddenProvider);
                  },
                  child: Text(tr.storeWantedNotMine),
                ),
              ),
            const SizedBox(width: 8),
            // The theme's buttons are full width: each takes its share of the row.
            Expanded(
              child: FilledButton(
                key: Key('wanted-offer-${post['id']}'),
                onPressed: () => _offer(context, ref, post, mine),
                child: Text(mine == null ? tr.storeWantedSendPrice : tr.storeWantedChangePrice, textAlign: TextAlign.center),
              ),
            ),
          ]),
      ]),
    );
  }
}

Future<void> _offer(BuildContext context, WidgetRef ref, Map<String, dynamic> post, Map<String, dynamic>? mine) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _OfferSheet(post: post, mine: mine),
  );
  if (sent == true) {
    ref.invalidate(wantedNearYouProvider);
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sentWellTellYouIfThe)));
  }
}

class _OfferSheet extends HookConsumerWidget {
  const _OfferSheet({required this.post, this.mine});
  final Map<String, dynamic> post;
  final Map<String, dynamic>? mine;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final price = useTextEditingController(text: mine?['price'] is num ? '${(mine!['price'] as num).round()}' : '');
    final note = useTextEditingController(text: mine?['note'] as String? ?? '');
    // A job asks when the provider can come; it shows beside the price on the customer's quotes.
    final job = post['kind'] == 'SERVICE';
    final when = useTextEditingController(text: mine?['when'] as String? ?? '');
    // Goods: the parcel size lets the buyer pay for a courier with the item. Left unpicked, delivery is agreed in the deal.
    final parcel = useState<String?>(mine?['parcel'] as String?);
    useListenable(price);
    final busy = useState(false);
    final error = useState<String?>(null);
    final value = int.tryParse(price.text);
    final ready = value != null && value >= 100 && !busy.value;
    Future<void> send() async {
      if (!ready) return;
      busy.value = true;
      error.value = null;
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'wantedOffer', {'id': post['id'], 'price': value, 'note': note.text.trim(), if (job) 'when': when.text.trim(), if (!job && parcel.value != null) 'parcel': parcel.value});
        if (context.mounted) Navigator.of(context).pop(true);
      } catch (e) {
        error.value = failureText(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 18, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.yourPriceFor('${post['item']}'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: _ink)),
          const SizedBox(height: 4),
          Text(tr.ifTheBuyerTakesItThey,
              style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
          const SizedBox(height: 14),
          TextField(
            controller: price,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
            decoration: const InputDecoration(labelText: 'Price', prefixText: '₦ '),
          ),
          if (job) ...[
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('wanted-offer-when'),
              controller: when,
              maxLength: 40,
              decoration: InputDecoration(labelText: tr.buy2QuoteWhenLabel, hintText: tr.buy2QuoteWhenHint),
            ),
          ],
          if (!job) ...[
            const SizedBox(height: 12),
            Text(tr.parcelSizeTitle, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _ink)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in parcelSizes)
                DlvChip(key: ValueKey('wanted-offer-parcel-${s.$1}'), label: parcelSizeLabel(s.$1), selected: parcel.value == s.$1, onTap: busy.value ? null : () => parcel.value = parcel.value == s.$1 ? null : s.$1),
            ]),
            const SizedBox(height: 6),
            Text(tr.wantedOfferParcelHelp, style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey700)),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: note,
            maxLength: 160,
            decoration: InputDecoration(labelText: tr.rtWantedAbout, hintText: tr.rtWantedAboutHint),
          ),
          if (error.value != null) Text(error.value!, style: const TextStyle(fontSize: 13, color: AppColors.error)),
          const SizedBox(height: 8),
          FilledButton(onPressed: ready ? send : null, child: Text(busy.value ? tr.rtSending : tr.rtSendMyPrice)),
        ]),
      ),
    );
  }
}

/// Entry card for the seller's shop tools: opens the list when buyers near them are looking for something.
class WantedNearYouCard extends ConsumerWidget {
  const WantedNearYouCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(wantedNearYouProvider).value;
    final count = (d?['posts'] as List?)?.length ?? 0;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => const WantedNearYouRoute().push(context),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 36, height: 36,
              decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(10)),
              child: const Center(child: PhosphorIcon(PhosphorIconsFill.megaphone, size: 18, color: AppColors.secondary)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.buyersLookingNearYou, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _ink)),
                const SizedBox(height: 2),
                Text(count == 0 ? tr.rtWantedAnswer : tr.rtWantedRequests(count),
                    style: const TextStyle(fontSize: 12, color: _grey)),
              ]),
            ),
            const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey500),
          ]),
        ),
      ),
    );
  }
}
