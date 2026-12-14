import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'dart:async';

import 'package:cleer/domain/policies/find_request.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy2.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/storefront/find/find_ask_screen.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer/ui/storefront/widgets/ng_places.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cleer/ui/core/localization/tr.dart';

/// "Your requests" on Find a product: which shops from Google the buyer asked about an item, and what each answered.
/// Asked from the buyer's own WhatsApp or phone, Cleer cannot see the reply, so the buyer records it with a tap. Asked
/// by Cleer for the buyer (where that is switched on), the shop's reply is recorded by the server and shown here.
/// The server nudges the buyer when a shop is slow (2 hours) or a deal is not accepted (24 hours).

enum ShopAnswer { asked, hasIt, no, noReply }

ShopAnswer _answer(Object? s) => switch (s) {
      'HAS_IT' => ShopAnswer.hasIt,
      'NO' => ShopAnswer.no,
      'NO_REPLY' => ShopAnswer.noReply,
      _ => ShopAnswer.asked,
    };
String _wire(ShopAnswer a) => switch (a) {
      ShopAnswer.hasIt => 'HAS_IT',
      ShopAnswer.no => 'NO',
      ShopAnswer.noReply => 'NO_REPLY',
      ShopAnswer.asked => 'ASKED',
    };

class AskedShop {
  AskedShop.fromJson(Map<String, dynamic> j)
      : key = j['key'] as String,
        name = j['name'] as String,
        phone = j['phone'] as String?,
        mapUrl = j['mapUrl'] as String?,
        askedAt = DateTime.tryParse(j['askedAt']?.toString() ?? '') ?? DateTime.now(),
        answer = _answer(j['state']),
        agreementId = j['agreementId'] as String?,
        cleerAskedAt = DateTime.tryParse(j['cleerAskedAt']?.toString() ?? ''),
        reply = j['reply'] is String && (j['reply'] as String).trim().isNotEmpty ? (j['reply'] as String).trim() : null,
        cleerFailed = j['cleerFailed'] == true;
  final String key;
  final String name;
  final String? phone;
  final String? mapUrl;
  final DateTime askedAt;
  final ShopAnswer answer;
  final String? agreementId;

  /// Cleer asked this shop on WhatsApp for the buyer: when, what the shop wrote back when it was not a plain yes or
  /// no, and whether the message could not be sent.
  final DateTime? cleerAskedAt;
  final String? reply;
  final bool cleerFailed;
  bool get cleerAsking => cleerAskedAt != null && !cleerFailed;
}

/// A verified Cleer shop's answer to the buyer's Wanted post.
class ShopOffer {
  ShopOffer.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        storeName = j['storeName'] as String? ?? 'A Cleer shop',
        handle = j['handle'] as String?,
        price = (j['price'] as num).toDouble(),
        note = j['note'] as String?,
        state = j['state'] as String? ?? 'OPEN',
        agreementId = j['agreementId'] as String?,
        completed = (j['sellerCompleted'] as num?)?.toInt() ?? 0,
        trust = (j['sellerTrust'] as num?)?.toInt(),
        shopCity = j['shopCity'] as String?,
        pickup = j['pickup'] == true,
        courier = j['courier'] == true,
        when = j['when'] as String?;
  final String id, storeName, state;
  final String? handle, note, agreementId;
  final double price;
  final int completed;

  /// The shop's trust score when it answered, where it is, how it hands over, and (for a job) when it can come.
  final int? trust;
  final String? shopCity, when;
  final bool pickup, courier;
}

class ProductRequestView {
  ProductRequestView.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        item = j['item'] as String,
        area = j['area'] as String?,
        shops = [for (final s in j['shops'] as List? ?? const []) AskedShop.fromJson(Map<String, dynamic>.from(s as Map))],
        wanted = j['wanted'] == true,
        sellersTold = (j['sellersTold'] as num?)?.toInt() ?? 0,
        offers = [for (final o in j['offers'] as List? ?? const []) ShopOffer.fromJson(Map<String, dynamic>.from(o as Map))],
        find = FindRequest.fromWire(item: j['item'] as String, area: j['area'] as String?, budget: j['budget'] as num?, kind: j['kind'], spec: j['spec']);
  final String id;
  final String item;
  final String? area;
  final List<AskedShop> shops;
  /// Posted to Cleer shops near the buyer ("Wanted"), how many were told, and what they offered.
  final bool wanted;
  final int sellersTold;
  final List<ShopOffer> offers;

  /// The request as Find-Ask / Find-Quotes show it: product or job, type or includes and when, budget.
  final FindRequest find;

  /// Offers still on the table or taken (Find-Ask counts them as replies).
  List<ShopOffer> get liveOffers => [for (final o in offers) if (o.state == 'OPEN' || o.state == 'ACCEPTED') o];

  int get hasItCount => shops.where((s) => s.answer == ShopAnswer.hasIt).length;
  AskedShop? shop(String key) => shops.where((s) => s.key == key).firstOrNull;

  /// "Asked 3 shops · 1 has it", or the deal waiting to be accepted.
  String get summary {
    final taken = offers.where((o) => o.state == 'ACCEPTED').firstOrNull;
    if (taken != null) return 'You took ${taken.storeName}’s offer · pay to lock it in';
    final deal = shops.where((s) => s.agreementId != null).firstOrNull;
    if (deal != null) return 'Payment set up with ${deal.name} · waiting for them to accept';
    final open = offers.where((o) => o.state == 'OPEN').length;
    if (open > 0) return '$open offer${open == 1 ? '' : 's'} from Cleer shops';
    if (shops.isEmpty && wanted) return 'Posted to $sellersTold Cleer shop${sellersTold == 1 ? '' : 's'} near you · no offers yet';
    final asked = 'Asked ${shops.length} shop${shops.length == 1 ? '' : 's'}';
    return hasItCount > 0 ? '$asked · $hasItCount ha${hasItCount == 1 ? 's' : 've'} it' : '$asked · no answer yet';
  }
}

/// The buyer's open requests. Empty when signed out.
final productRequestsProvider = FutureProvider.autoDispose<List<ProductRequestView>>((ref) async {
  // Sellers reply with offers while the request is open on screen.
  rereadOnChange(ref);
  // The preview shows a posted request with replies (Find-Ask) and a job with quotes (Find-Quotes).
  if (ref.watch(guestModeProvider)) return [for (final r in SampleBuy2.requests()) ProductRequestView.fromJson(r)];
  if (ref.watch(authUseCaseProvider).value?.currentUserAuthIdentity == null) return const [];
  final r = Map<String, dynamic>.from(await runGrowth(ref.read(growthRepositoryProvider), 'productRequests') as Map);
  return [for (final x in r['requests'] as List? ?? const []) ProductRequestView.fromJson(Map<String, dynamic>.from(x as Map))];
});

/// The first message to a shop: a normal customer question, with no link and no sign-up pitch.
String askShopMessage({required String item, String? area, String? firstName, String? found, String? link}) {
  // [found] and [link] are the shop's own product page or post, when Ava found the exact item there.
  final b = StringBuffer(found == null || link == null
      ? 'Hello, I found your shop on Google Maps. Do you have $item? How much is it?'
      : 'Hello, I saw this on your page: $found ($link). Do you still have it? How much is it?');
  if (area != null && area.trim().isNotEmpty) b.write(' I’m in ${area.trim()}.');
  if (firstName != null && firstName.trim().isNotEmpty) b.write(' – ${firstName.trim()}');
  return b.toString();
}

/// A gentle follow-up when a shop has not answered.
String remindShopMessage(String item) => 'Hello again, just checking: do you have $item?';

/// Opens a WhatsApp chat with [phone] (+234…) and [text] typed in. Copies the text when this device has no WhatsApp.
/// Returns true when WhatsApp opened.
Future<bool> openWhatsAppTo(BuildContext context, String? phone, String text) async {
  final url = Uri.https('wa.me', phone == null ? '/' : '/${phone.replaceFirst('+', '')}', {'text': text});
  try {
    if (await launchUrl(url, mode: LaunchMode.externalApplication)) return true;
  } catch (_) {
    // No app for this link here (a desktop browser without WhatsApp, for one).
  }
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr.messageCopiedPasteItIntoWhatsapp)));
  }
  return false;
}

/// Records that the buyer asked (or reminded) a shop. Quietly does nothing when signed out or offline: the message
/// itself has already gone from the buyer's phone.
Future<ProductRequestView?> recordShopAsk(WidgetRef ref, {required String item, String? area, required Map<String, dynamic> shop}) async {
  if (ref.read(authUseCaseProvider).value?.currentUserAuthIdentity == null) return null;
  try {
    final r = await runGrowth(ref.read(growthRepositoryProvider), 'productRequestAsk', {
      'item': item,
      'area': ?area,
      'shop': {'name': shop['name'], 'phone': shop['phone'], 'mapUrl': shop['mapUrl']},
    });
    ref.invalidate(productRequestsProvider);
    return ProductRequestView.fromJson(Map<String, dynamic>.from(r as Map));
  } catch (_) {
    return null;
  }
}

Future<void> _setAnswer(BuildContext context, WidgetRef ref, ProductRequestView r, AskedShop s, ShopAnswer a) async {
  try {
    await runGrowth(ref.read(growthRepositoryProvider), 'productRequestShop', {'id': r.id, 'shopKey': s.key, 'state': _wire(a)});
    ref.invalidate(productRequestsProvider);
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
  }
}

Future<void> _close(BuildContext context, WidgetRef ref, ProductRequestView r, {required bool found}) async {
  try {
    await runGrowth(ref.read(growthRepositoryProvider), 'productRequestClose', {'id': r.id, 'reason': found ? 'FOUND' : 'STOPPED'});
    ref.invalidate(productRequestsProvider);
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
  }
}

/// Where "They have it, set up payment" goes: Send funds with the item and the shop's number filled in.
/// Signed out, sign-in comes first and brings the buyer back here.
String setUpPaymentLocation({required String item, required String phone, String? requestId, String? shopKey}) =>
    CreateAgreementRoute(type: .send, item: item, to: phone, req: requestId, shop: shopKey).location;

void openSetUpPayment(BuildContext context, WidgetRef ref, String location) {
  final signedIn = ref.read(authUseCaseProvider).value?.currentUserAuthIdentity != null;
  if (signedIn) {
    context.push(location);
  } else {
    LoginRoute(redirectTo: location).push(context);
  }
}

String _ago(DateTime t) {
  final m = DateTime.now().difference(t).inMinutes;
  if (m < 1) return 'just now';
  if (m < 60) return '$m min ago';
  final h = m ~/ 60;
  if (h < 24) return '$h hour${h == 1 ? '' : 's'} ago';
  final d = h ~/ 24;
  return '$d day${d == 1 ? '' : 's'} ago';
}

const _ink = AppColors.grey1000, _grey = AppColors.grey600, _navy = AppColors.secondary, _blue = AppColors.blue700;
TextStyle _t(double size, {FontWeight w = FontWeight.w400, Color c = _ink, double? h}) => TextStyle(fontSize: size, fontWeight: w, color: c, height: h);

/// The list at the top of Find a product. [onAskAnother] searches again for the item so the buyer can pick a shop.
class YourRequestsSection extends ConsumerWidget {
  const YourRequestsSection({super.key, required this.onAskAnother});
  final void Function(String item) onAskAnother;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(productRequestsProvider).value ?? const [];
    if (requests.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.yourRequests, style: _t(15, w: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(tr.shopsYouAskedTapWhatEach, style: _t(12, c: _grey, h: 1.4)),
        const SizedBox(height: 10),
        for (final r in requests) _RequestCard(request: r, onAskAnother: onAskAnother),
      ]),
    );
  }
}

class _RequestCard extends ConsumerWidget {
  const _RequestCard({required this.request, required this.onAskAnother});
  final ProductRequestView request;
  final void Function(String item) onAskAnother;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = request;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.item, style: _t(15, w: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(r.summary, style: _t(12, c: _grey)),
          ]),
        ),
        for (final s in r.shops) _ShopRow(request: r, shop: s),
        for (final o in r.offers.where((o) => o.state == 'OPEN' || o.state == 'ACCEPTED')) _OfferRow(request: r, offer: o),
        // Find-Ask / Find-Quotes: the request as sent, the replies counted, each with how it would reach you.
        if (r.wanted)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: OutlinedButton.icon(
              key: ValueKey('request-open-${r.id}'),
              onPressed: () => FindAskScreen.open(context, r.id),
              icon: const PhosphorIcon(PhosphorIconsBold.listChecks, size: 16),
              label: Text(r.find.isService ? tr.buy2SeeQuotes(r.liveOffers.length) : tr.buy2SeeReplies(r.liveOffers.length)),
            ),
          ),
        if (r.wanted && r.offers.isEmpty && r.shops.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            child: Text(tr.alsoPostedToCleerShopNear('${r.sellersTold}', '${r.sellersTold == 1 ? '' : 's'}'), style: _t(12, c: _grey, h: 1.4)),
          ),
        if (!r.wanted)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: OutlinedButton.icon(
              onPressed: () => showPostWantedSheet(context, ref, item: r.item, area: r.area, state: parentCity(r.area ?? '')),
              icon: const PhosphorIcon(PhosphorIconsBold.megaphone, size: 16),
              label: Text(tr.alsoAskCleerShopsNearYou),
            ),
          ),
        const Divider(height: 1, color: AppColors.surfaceSoft),
        Row(children: [
          for (final (label, onTap, quiet) in [
            ('Ask another shop', () => onAskAnother(r.item), false),
            ('Found it', () => _close(context, ref, r, found: true), false),
            ('Stop looking', () => _close(context, ref, r, found: false), true),
          ])
            Expanded(
              child: TextButton(
                onPressed: onTap,
                style: TextButton.styleFrom(
                  foregroundColor: quiet ? AppColors.grey700 : AppColors.brandDeep,
                  textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                ),
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
        ]),
      ]),
    );
  }
}

class _ShopRow extends ConsumerWidget {
  const _ShopRow({required this.request, required this.shop});
  final ProductRequestView request;
  final AskedShop shop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = shop;
    final waiting = s.answer == ShopAnswer.asked || s.answer == ShopAnswer.noReply;
    // After half an hour with no answer, the quickest ways to move on come first.
    final slow = waiting && DateTime.now().difference(s.askedAt) >= const Duration(minutes: 30);
    final (label, fg, bg) = switch (s.answer) {
      ShopAnswer.hasIt => ('Has it', AppColors.success, AppColors.successLight),
      ShopAnswer.no => ('Doesn’t have it', AppColors.grey700, AppColors.surfaceMuted),
      ShopAnswer.noReply => ('No reply yet', AppColors.amberText, AppColors.amberTint),
      ShopAnswer.asked => ('Asked ${_ago(s.askedAt)}', _blue, AppColors.infoLight),
    };
    Widget chip(String text, VoidCallback onTap, {bool strong = false}) => Padding(
          padding: const EdgeInsets.only(right: 6, top: 6),
          child: Material(
            color: strong ? AppColors.primary : Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: strong ? BorderSide.none : const BorderSide(color: AppColors.outline)),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Text(text, style: _t(12, w: FontWeight.w600, c: strong ? _navy : _ink)),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13, w: FontWeight.w600))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
            child: Text(label, style: _t(11, w: FontWeight.w600, c: fg)),
          ),
        ]),
        if (s.agreementId != null)
          Wrap(children: [chip('Open the deal', () => AgreementDetailsRoute(id: s.agreementId!).push(context), strong: true)])
        else if (s.answer == ShopAnswer.hasIt && s.phone != null)
          Wrap(children: [
            chip('Set up payment', strong: true, () => openSetUpPayment(context, ref,
                setUpPaymentLocation(item: request.item, phone: s.phone!, requestId: request.id, shopKey: s.key))),
            chip('Doesn’t have it', () => _setAnswer(context, ref, request, s, ShopAnswer.no)),
          ])
        else if (waiting)
          Wrap(children: [
            chip('Has it', () => _setAnswer(context, ref, request, s, ShopAnswer.hasIt), strong: !slow),
            chip('Doesn’t have it', () => _setAnswer(context, ref, request, s, ShopAnswer.no)),
            if (!slow && s.answer == ShopAnswer.asked) chip('No reply yet', () => _setAnswer(context, ref, request, s, ShopAnswer.noReply)),
            if (slow && s.phone != null) ...[
              chip('Call', () => _call(context, s.phone!)),
              chip('Remind', () async {
                await openWhatsAppTo(context, s.phone, remindShopMessage(request.item));
                await recordShopAsk(ref, item: request.item, area: request.area, shop: {'name': s.name, 'phone': s.phone, 'mapUrl': s.mapUrl});
              }),
            ],
          ]),
        if (s.reply != null) ...[
          const SizedBox(height: 6),
          Text(tr.findShopSaid(s.reply!), key: const ValueKey('shop-reply'), style: _t(12, c: _ink, h: 1.4)),
        ] else if (s.cleerFailed) ...[
          const SizedBox(height: 6),
          Text(tr.findCleerCouldNotAsk, style: _t(11, c: AppColors.amberText, h: 1.4)),
        ] else if (s.cleerAsking && waiting) ...[
          const SizedBox(height: 6),
          Text(tr.findCleerAskedWaiting, style: _t(11, c: _grey, h: 1.4)),
        ],
        if (slow && s.agreementId == null) ...[
          const SizedBox(height: 6),
          Text(tr.noReplyForAWhileCall, style: _t(11, c: _grey, h: 1.4)),
        ],
      ]),
    );
  }
}

Future<void> _call(BuildContext context, String phone) async {
  try {
    if (await launchUrl(Uri(scheme: 'tel', path: phone))) return;
  } catch (_) {
    // Desktop browsers and some devices cannot place calls.
  }
  await Clipboard.setData(ClipboardData(text: phone));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.numberCopied('$phone'))));
  }
}

/// A small card on Home while a request is open, so the buyer does not have to remember who they asked.
class ProductRequestsHomeCard extends ConsumerWidget {
  const ProductRequestsHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(productRequestsProvider).value ?? const [];
    if (requests.isEmpty) return const SizedBox.shrink();
    final r = requests.first;
    final more = requests.length - 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => const NearbyStorefrontsRoute().push(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(10)),
                child: const Center(child: PhosphorIcon(PhosphorIconsFill.chatsCircle, size: 18, color: _navy)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(more > 0 ? '${r.item} and $more more' : r.item, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14, w: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(r.summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(12, c: _grey, h: 1.35)),
                ]),
              ),
              const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey500),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One offer from a verified Cleer shop. Taking it makes a deal at that price for the buyer to pay into escrow.
class _OfferRow extends HookConsumerWidget {
  const _OfferRow({required this.request, required this.offer});
  final ProductRequestView request;
  final ShopOffer offer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = offer;
    final busy = useState(false);
    Future<void> take() async {
      if (busy.value) return;
      busy.value = true;
      try {
        final r = Map<String, dynamic>.from(await runGrowth(ref.read(growthRepositoryProvider), 'wantedAcceptOffer', {'id': request.id, 'offerId': o.id}) as Map);
        ref.invalidate(productRequestsProvider);
        final id = r['agreementId'] as String;
        // The shop gave a parcel size: the buyer picks a courier now, so the price is on the deal before they pay.
        if (r['courier'] == true && context.mounted) await addCourierToNewDeal(context, ref, id, o.price.toDouble());
        if (context.mounted) AgreementDetailsRoute(id: id, action: 'pay').push(context);
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> noThanks() async {
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'wantedDeclineOffer', {'id': request.id, 'offerId': o.id});
        ref.invalidate(productRequestsProvider);
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    final price = '₦${o.price.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 6, 14, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Flexible(child: Text(o.storeName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13, w: FontWeight.w600))),
          const SizedBox(width: 4),
          const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 13, color: AppColors.green700),
          const Spacer(),
          Text(price, style: _t(15, w: FontWeight.w700)),
        ]),
        Text(['On Cleer · protected', if (o.completed > 0) '${o.completed} deal${o.completed == 1 ? '' : 's'}'].join(' · '), style: _t(11, c: AppColors.success)),
        if (o.note != null && o.note!.isNotEmpty) ...[const SizedBox(height: 4), Text('“${o.note}”', style: _t(12, c: AppColors.grey800, h: 1.4))],
        const SizedBox(height: 8),
        if (o.state == 'ACCEPTED' && o.agreementId != null)
          FilledButton(onPressed: () => AgreementDetailsRoute(id: o.agreementId!).push(context), child: Text(tr.openTheDealAndPay))
        else
          Wrap(spacing: 6, runSpacing: 6, children: [
            FilledButton(onPressed: busy.value ? null : take, child: Text(busy.value ? 'Making the deal…' : 'Take offer · pay through Cleer')),
            if (o.handle != null) OutlinedButton(onPressed: () => PublicStorefrontRoute(handle: o.handle!).push(context), child: Text(tr.viewShop)),
            TextButton(onPressed: noThanks, style: TextButton.styleFrom(foregroundColor: AppColors.grey700), child: Text(tr.noThanks)),
          ]),
      ]),
    );
  }
}

/// Posts what the buyer wants to verified Cleer shops in their area. Signed out, sign-in comes first.
Future<void> showPostWantedSheet(BuildContext context, WidgetRef ref, {required String item, String? area, String? state}) async {
  if (ref.read(authUseCaseProvider).value?.currentUserAuthIdentity == null) {
    LoginRoute(redirectTo: const NearbyStorefrontsRoute().location).push(context);
    return;
  }
  final posted = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _WantedSheet(item: item, area: area, state: state),
  );
  if (posted != null) {
    ref.invalidate(productRequestsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(posted == 0
          ? 'Posted. No Cleer shop near you yet, but your request stays up for a week.'
          : 'Posted to $posted Cleer shop${posted == 1 ? '' : 's'} near you. Offers will show in Your requests.')));
    }
  }
}

class _WantedSheet extends HookConsumerWidget {
  const _WantedSheet({required this.item, this.area, this.state});
  final String item;
  final String? area, state;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final what = useTextEditingController(text: item);
    final budget = useTextEditingController();
    useListenable(what);
    final busy = useState(false);
    final error = useState<String?>(null);
    final ready = what.text.trim().length >= 2 && !busy.value && ((area ?? '').isNotEmpty || (state ?? '').isNotEmpty);
    Future<void> post() async {
      if (!ready) return;
      busy.value = true;
      error.value = null;
      try {
        final r = Map<String, dynamic>.from(await runGrowth(ref.read(growthRepositoryProvider), 'wantedPost', {
          'item': what.text.trim(), 'area': ?area, 'state': ?state,
          if (int.tryParse(budget.text) case final b?) 'budget': b,
        }) as Map);
        if (context.mounted) Navigator.of(context).pop((r['sellersTold'] as num?)?.toInt() ?? 0);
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
          Text(tr.askCleerShopsNearYou, style: _t(17, w: FontWeight.w600)),
          const SizedBox(height: 4),
          Text((area ?? '').isNotEmpty ? tr.requestsVerifiedShopsInAreaSeeIt(area!) : tr.requestsVerifiedShopsSeeIt,
              style: _t(13, c: AppColors.grey700, h: 1.4)),
          const SizedBox(height: 14),
          TextField(controller: what, maxLength: 100, decoration: const InputDecoration(labelText: 'What you want')),
          const SizedBox(height: 6),
          TextField(
            controller: budget,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
            decoration: const InputDecoration(labelText: 'Budget (optional)', prefixText: '₦ '),
          ),
          if ((area ?? '').isEmpty && (state ?? '').isEmpty) ...[
            const SizedBox(height: 8),
            Text(tr.searchWithYourAreaFirstSo, style: _t(12, c: AppColors.amberText)),
          ],
          if (error.value != null) ...[const SizedBox(height: 8), Text(error.value!, style: _t(13, c: AppColors.error))],
          const SizedBox(height: 12),
          FilledButton(onPressed: ready ? post : null, child: Text(busy.value ? 'Posting…' : 'Post to Cleer shops')),
        ]),
      ),
    );
  }
}

/// Cleer asks the shop on WhatsApp for the buyer (server: productRequestAskForMe). The shop is named by its Google
/// place id only: the server sends to the number Google gave it, never one from the app. Returns a refusal to show.
Future<String?> askShopForMe(WidgetRef ref, {required String item, String? area, required String placeId, String? mapUrl}) async {
  try {
    await runGrowth(ref.read(growthRepositoryProvider), 'productRequestAskForMe', {'item': item, 'area': ?area, 'placeId': placeId, 'mapUrl': ?mapUrl});
    ref.invalidate(productRequestsProvider);
    return null;
  } catch (e) {
    return failureText(e);
  }
}
