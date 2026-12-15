import 'dart:math' as math;

import 'package:cleer/domain/policies/find_request.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/common/with_cleer_label.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/storefront/find/find_edit_screen.dart';
import 'package:cleer/ui/storefront/find/find_widgets.dart';
import 'package:cleer/ui/storefront/widgets/ng_places.dart';
import 'package:cleer/ui/storefront/widgets/product_requests.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Posts [request] to verified Cleer shops near the buyer (growth action wantedPost) and returns the request id.
/// [area] is the city or area searched; the state it sits in widens the shops told. Signed out, sign-in comes first.
/// [near]: the buyer's location to two decimals, when Find has it, so sellers see "within 10 km" (never the point).
Future<String?> postFindRequest(BuildContext context, WidgetRef ref, FindRequest request, {required String area, ({double latitude, double longitude})? near}) async {
  if (ref.read(guestModeProvider)) {
    // The preview has its own posted request and job to open.
    return request.isService ? 'req-sink' : 'req-rice';
  }
  if (ref.read(authUseCaseProvider).value?.currentUserAuthIdentity == null) {
    LoginRoute(redirectTo: const NearbyStorefrontsRoute().location).push(context);
    return null;
  }
  try {
    final r = Map<String, dynamic>.from(await runGrowth(ref.read(growthRepositoryProvider), 'wantedPost', {
      'item': request.item,
      'area': area,
      'state': ?parentCity(area),
      'budget': ?request.budget,
      'kind': request.isService ? 'SERVICE' : 'PRODUCT',
      'spec': request.spec,
      if (near != null) 'latitude': near.latitude,
      if (near != null) 'longitude': near.longitude,
    }) as Map);
    ref.invalidate(productRequestsProvider);
    return r['id'] as String?;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failureText(e))));
    }
    return null;
  }
}

/// Find-Ask and Find-Quotes: the request the buyer sent to Cleer shops near them, how many have replied, and
/// each reply with its price; taking one makes a deal at that price for the buyer to pay into escrow.
class FindAskScreen extends HookConsumerWidget {
  const FindAskScreen({super.key, required this.requestId});
  final String requestId;

  static Future<void> open(BuildContext context, String requestId) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FindAskScreen(requestId: requestId)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(productRequestsProvider);
    final r = requests.value?.where((x) => x.id == requestId).firstOrNull;
    final service = r?.find.isService ?? false;

    Future<void> change() async {
      if (r == null) return;
      // A request goes to shops in the area or its city, so there is no radius to choose here.
      final edited = await FindEditScreen.open(context, r.find, const []);
      if (edited == null || !context.mounted) return;
      final id = await postFindRequest(context, ref, edited, area: edited.where.isNotEmpty ? edited.where : (r.area ?? ''));
      if (id == null || !context.mounted || id == requestId) return;
      await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => FindAskScreen(requestId: id)));
    }

    if (r == null) {
      return FlowPage(
        title: tr.buy2AskTitle,
        children: [
          if (requests.isLoading) const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: AppColors.brandDeep)))
          else KitNote(text: tr.buy2AskClosed),
        ],
      );
    }
    final told = math.max(r.sellersTold, r.liveOffers.length);
    return FlowPage(
      title: service ? tr.buy2QuotesTitle : tr.buy2AskTitle,
      listenText: service ? tr.buy2QuotesSent : tr.buy2AskSent,
      primaryLabel: service ? tr.buy2QuotesChange : tr.buy2AskChange,
      primaryKey: const Key('find-ask-change'),
      onPrimary: () => guestGuard(context, ref, change),
      children: [
        FlowHeading(service ? tr.buy2QuotesHeading : tr.buy2AskHeading),
        KitCard(
          child: Column(children: [
            for (final (label, value) in findRequestLines(r.find, whereLine: r.area))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 72, child: Text(label, style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
                  Expanded(child: Text(value, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
                ]),
              ),
          ]),
        ),
        const Gap(10),
        KitNote(text: service ? tr.buy2QuotesSent : tr.buy2AskSent, icon: PhosphorIconsRegular.megaphone),
        const Gap(14),
        Row(children: [
          Expanded(child: Text(service ? tr.buy2QuotesSoFar : tr.buy2RepliesSoFar, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w600))),
          Text(
            service ? tr.buy2QuotesCount(r.liveOffers.length, told) : tr.buy2RepliesCount(r.liveOffers.length, told),
            key: const Key('find-ask-count'),
            style: context.typo.bodySmall.copyWith(color: AppColors.grey700, fontWeight: FontWeight.w600),
          ),
        ]),
        const Gap(8),
        if (r.liveOffers.isEmpty) KitNote(text: told == 0 ? tr.buy2AskNoShops : tr.buy2AskNoRepliesYet),
        for (final o in r.liveOffers) _ReplyRow(request: r, offer: o, service: service),
        const Gap(6),
        Text(service ? tr.buy2QuotesMore : tr.buy2AskMore, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      ],
    );
  }
}

class _ReplyRow extends HookConsumerWidget {
  const _ReplyRow({required this.request, required this.offer, required this.service});
  final ProductRequestView request;
  final ShopOffer offer;
  final bool service;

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
        if (context.mounted) await AgreementDetailsRoute(id: r['agreementId'] as String).push(context);
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final how = service
        ? (o.when == null ? null : tr.buy2QuoteCanCome(o.when!))
        : o.courier
            ? tr.buy2ReplyDelivers
            : o.pickup && (o.shopCity ?? '').isNotEmpty
                ? tr.buy2ReplyPickupIn(o.shopCity!)
                : null;
    final line = [if (o.trust != null) tr.buy2Trust(o.trust!), ?how].join(' · ');
    final taken = o.state == 'ACCEPTED' && o.agreementId != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: KitCard(
        key: Key('find-reply-${o.id}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
              child: Center(child: Text(shopInitials(o.storeName), style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.brandDeep))),
            ),
            const Gap(10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(o.storeName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w600))),
                  const Gap(4),
                  const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 13, color: AppColors.green700),
                ]),
                if (line.isNotEmpty) Text(line, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
              ]),
            ),
            Text(naira(o.price), style: context.typo.titleMedium.copyWith(fontWeight: FontWeight.w700)),
          ]),
          if ((o.note ?? '').isNotEmpty) ...[
            const Gap(6),
            Text(tr.buy2ReplyNote(o.note!), style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
          ],
          const Gap(10),
          FilledButton(
            key: Key('find-reply-take-${o.id}'),
            onPressed: busy.value
                ? null
                : () => taken ? AgreementDetailsRoute(id: o.agreementId!).push(context) : guestGuard(context, ref, take),
            child: taken
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    const PhosphorIcon(PhosphorIconsBold.lockSimple, size: 15),
                    const Gap(8),
                    Flexible(child: Text(tr.openTheDealAndPay)),
                  ])
                : WithCleerLabel(service ? tr.buy2BookSafely : tr.buy2BuySafely),
          ),
        ]),
      ),
    );
  }
}
