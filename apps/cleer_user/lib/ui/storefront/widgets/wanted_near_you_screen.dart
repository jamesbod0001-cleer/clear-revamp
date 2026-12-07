import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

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
  if (m < 60) return m < 1 ? 'just now' : '$m min ago';
  final h = m ~/ 60;
  return h < 24 ? '$h hour${h == 1 ? '' : 's'} ago' : '${h ~/ 24} day${h ~/ 24 == 1 ? '' : 's'} ago';
}

class WantedNearYouScreen extends ConsumerWidget {
  const WantedNearYouScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(wantedNearYouProvider);
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: const Text('Buyers looking near you'), backgroundColor: AppColors.surfaceMuted),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: RefreshIndicator(
              onRefresh: () async => ref.invalidate(wantedNearYouProvider),
              child: data.when(
                loading: () => const Center(child: CircularProgressIndicator(color: AppColors.secondary)),
                error: (e, _) => ListView(padding: const EdgeInsets.all(24), children: [
                  Text(failureText(e), textAlign: TextAlign.center, style: const TextStyle(color: _grey)),
                  TextButton(onPressed: () => ref.invalidate(wantedNearYouProvider), child: const Text('Try again')),
                ]),
                data: (d) {
                  final posts = [for (final p in d['posts'] as List? ?? const []) Map<String, dynamic>.from(p as Map)];
                  if (d['shopLive'] != true) {
                    return ListView(padding: const EdgeInsets.all(24), children: [
                      const Text('Open your Cleer shop to see what buyers near you are looking for, and answer them with your price.',
                          style: TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey800)),
                      const SizedBox(height: 16),
                      FilledButton(onPressed: () => StorefrontRoute().push(context), child: const Text('Open my shop')),
                    ]);
                  }
                  return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
                    Text('Buyers in ${d['shopCity'] ?? 'your city'} posted these on Find a product. Send your price: if they take it, they pay through Cleer before you deliver.',
                        style: const TextStyle(fontSize: 13, height: 1.45, color: _grey)),
                    const SizedBox(height: 14),
                    if (posts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Text('Nothing right now. We’ll tell you when a buyer near you posts something.', textAlign: TextAlign.center, style: TextStyle(color: _grey)),
                      ),
                    for (final p in posts) _PostCard(post: p),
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
          Flexible(child: Text('${post['buyerName']} · ${post['area'] ?? ''} · ${_ago(post['postedAt'] as String?)}', style: const TextStyle(fontSize: 12, color: _grey))),
          if (post['buyerVerified'] == true) ...[
            const SizedBox(width: 4),
            const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 13, color: AppColors.green700),
          ],
        ]),
        if (budget is num) ...[
          const SizedBox(height: 4),
          Text('Budget about ${_naira(budget)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.grey800)),
        ],
        const SizedBox(height: 10),
        if (state == 'ACCEPTED' && mine?['agreementId'] is String)
          FilledButton(onPressed: () => AgreementDetailsRoute(id: mine!['agreementId'] as String).push(context), child: const Text('They took your offer · open the deal'))
        else if (state == 'DECLINED' || state == 'ENDED')
          const Text('The buyer went with another offer.', style: TextStyle(fontSize: 13, color: _grey))
        else
          Row(children: [
            if (mine != null)
              Expanded(child: Text('Your offer: ${_naira(mine['price'] as num)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.success))),
            if (mine == null) const Spacer(),
            FilledButton(
              onPressed: () => _offer(context, ref, post, mine),
              child: Text(mine == null ? 'I have it · send my price' : 'Change price'),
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
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sent. We’ll tell you if the buyer takes it.')));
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
        await runGrowth(ref.read(growthRepositoryProvider), 'wantedOffer', {'id': post['id'], 'price': value, 'note': note.text.trim()});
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
          Text('Your price for ${post['item']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: _ink)),
          const SizedBox(height: 4),
          const Text('If the buyer takes it, they pay through Cleer and you deliver. Don’t add phone numbers or links: they are removed.',
              style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
          const SizedBox(height: 14),
          TextField(
            controller: price,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
            decoration: const InputDecoration(labelText: 'Price', prefixText: '₦ '),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: note,
            maxLength: 160,
            decoration: const InputDecoration(labelText: 'About it (optional)', hintText: 'For example: UK used, 90% battery, with charger'),
          ),
          if (error.value != null) Text(error.value!, style: const TextStyle(fontSize: 13, color: AppColors.error)),
          const SizedBox(height: 8),
          FilledButton(onPressed: ready ? send : null, child: Text(busy.value ? 'Sending…' : 'Send my price')),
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
                const Text('Buyers looking near you', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _ink)),
                const SizedBox(height: 2),
                Text(count == 0 ? 'Answer buyers who post what they want' : '$count request${count == 1 ? '' : 's'} you can answer',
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
