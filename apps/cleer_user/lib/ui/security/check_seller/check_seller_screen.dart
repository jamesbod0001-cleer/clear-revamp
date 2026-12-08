import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy2.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/chat/widgets/chat_link_guard.dart' show isCleerLink;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_entry_screen.dart' show QrScanScreen;
import 'package:cleer/ui/trust/trust_band_ui.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_core/config/trust_bands.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The live Cleer shop a seller check matched (shared/scam-shield.ts sellerMatch).
class SellerMatch {
  const SellerMatch({required this.handle, required this.name, this.trust, required this.verified, required this.business});
  final String handle, name;
  final int? trust;
  final bool verified, business;

  static SellerMatch? fromJson(Object? j) => j is Map && j['handle'] is String
      ? SellerMatch(
          handle: j['handle'] as String,
          name: '${j['name'] ?? j['handle']}',
          trust: (j['trust'] as num?)?.round(),
          verified: j['verified'] == true,
          business: j['business'] == true,
        )
      : null;
}

/// What a seller check found: the report check's verdict and, for a shop link or handle, the live shop.
typedef SellerCheck = ({String kind, String title, String body, SellerMatch? seller});

/// The host of something that looks like a web link and isn't Cleer's, so the buyer is warned before anything is
/// looked up. Null for a Cleer link, a handle or a phone number.
String? outsideLinkHost(String text) {
  final t = text.trim();
  if (t.isEmpty || !(t.contains('://') || RegExp(r'^[\w-]+(\.[\w-]+)+(/|$)').hasMatch(t))) return null;
  if (isCleerLink(t.contains('://') ? t : 'https://$t')) return null;
  final host = Uri.tryParse(t.contains('://') ? t : 'https://$t')?.host ?? '';
  return host.isEmpty ? null : host;
}

/// Trust-Verify: a buyer who saw a Cleer badge on a social post checks the seller's link (or phone number) before
/// paying, learns that a picture of a badge proves nothing, and pays through the seller's real Cleer shop.
class CheckSellerScreen extends HookConsumerWidget {
  const CheckSellerScreen({super.key, this.initial = ''});
  final String initial;

  static Future<void> open(BuildContext context, {String initial = ''}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CheckSellerScreen(initial: initial)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = useTextEditingController(text: initial);
    final busy = useState(false);
    final result = useState<SellerCheck?>(null);
    final outside = useState<String?>(null);
    final guest = ref.watch(guestModeProvider);
    final host = AppConfig.publicHost;
    final sampleLink = '$host/s/${SampleBuy2.sellerLink}';

    Future<void> run() async {
      final text = q.text.trim();
      FocusScope.of(context).unfocus();
      result.value = null;
      outside.value = outsideLinkHost(text);
      if (text.isEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr.buy2CheckSellerEnter)));
        return;
      }
      // A link to another site is never looked up: the warning is the answer.
      if (outside.value != null) return;
      Map<dynamic, dynamic> r;
      if (guest && (text == sampleLink || text.endsWith('/s/${SampleBuy2.sellerLink}'))) {
        r = SampleBuy2.sellerCheck();
      } else {
        busy.value = true;
        try {
          final repo = ref.read(growthRepositoryProvider);
          final signedIn = ref.read(authUseCaseProvider).value?.currentUserAuthIdentity != null;
          r = (signedIn ? await runGrowth(repo, 'scamCheck', {'q': text}) : await runPublic(repo, 'scamCheck', {'q': text})) as Map;
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(failureText(e))));
          }
          return;
        } finally {
          if (context.mounted) busy.value = false;
        }
      }
      if (!context.mounted) return;
      result.value = (kind: '${r['kind']}', title: '${r['title']}', body: '${r['body']}', seller: SellerMatch.fromJson(r['seller']));
    }

    final r = result.value;
    final seller = r?.kind == 'bad' ? null : r?.seller;
    return FlowPage(
      title: tr.buy2CheckSellerTitle,
      listenText: '${tr.buy2CheckSellerSub} ${tr.buy2BadgeTitle}. ${tr.buy2BadgeBody}',
      primaryKey: const Key('check-seller-pay'),
      primaryLabel: seller == null ? tr.buy2CheckSellerRun : tr.buy2PaySellerSafely,
      onPrimary: busy.value ? null : seller == null ? run : () => PublicStorefrontRoute(handle: seller.handle).push<void>(context),
      secondaryLabel: tr.buy2ScanQrInstead,
      onSecondary: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const QrScanScreen())),
      children: [
        FlowHeading(tr.buy2CheckSellerTitle, sub: tr.buy2CheckSellerSub),
        FlowLabel(tr.buy2CheckSellerLabel),
        TextField(
          key: const Key('check-seller-input'),
          controller: q,
          maxLength: 200,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => run(),
          onChanged: (_) {
            result.value = null;
            outside.value = null;
          },
          decoration: InputDecoration(
            counterText: '',
            hintText: tr.buy2CheckSellerHint,
            suffixIcon: busy.value
                ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.brandDeep)))
                : IconButton(key: const Key('check-seller-run'), onPressed: run, icon: const PhosphorIcon(PhosphorIconsBold.magnifyingGlass, size: 18)),
          ),
        ),
        if (guest) ...[
          const Gap(6),
          KitChips(children: [KitChip(key: const Key('check-seller-try'), label: tr.buy2TryShopLink, selected: false, onTap: () => q.text = sampleLink)]),
        ],
        const Gap(12),
        if (outside.value case final h?)
          KitBanner(key: const Key('check-seller-outside'), tone: KitTone.bad, title: tr.buy2CheckNotCleer, text: tr.buy2CheckNotCleerBody(h, host))
        else if (r != null)
          if (seller != null)
            KitBanner(key: const Key('check-seller-real'), tone: KitTone.good, icon: PhosphorIconsFill.sealCheck, title: tr.buy2CheckSellerReal, text: sellerLine(seller))
          else if (r.kind == 'bad')
            KitBanner(key: const Key('check-seller-bad'), tone: KitTone.bad, title: r.title, text: r.body)
          else
            KitBanner(key: const Key('check-seller-none'), tone: KitTone.warn, title: r.seller == null ? tr.buy2CheckNoShop : r.title, text: '${r.body} ${tr.buy2CheckNoShopBody(host)}'),
        const Gap(12),
        KitBanner(tone: KitTone.warn, icon: PhosphorIconsFill.image, title: tr.buy2BadgeTitle, text: tr.buy2BadgeBody),
        const Gap(16),
        Text(tr.buy2ThreeChecks, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const Gap(8),
        KitCard(
          child: Column(children: [
            for (final (i, (title, sub)) in [
              (tr.buy2Check1, tr.buy2Check1Sub(host)),
              (tr.buy2Check2, tr.buy2Check2Sub),
              (tr.buy2Check3, tr.buy2Check3Sub),
            ].indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
                    child: Center(child: Text('${i + 1}', style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.brandDeep))),
                  ),
                  const Gap(10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                      Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                    ]),
                  ),
                ]),
              ),
          ]),
        ),
      ],
    );
  }
}

/// "Bimbo’s Bakes · Trust 88 · Excellent · ID and business verified."
String sellerLine(SellerMatch s) {
  final band = TrustBands.of(s.trust, hasHistory: s.trust != null);
  final look = trustBandLook(band);
  final trust = band == TrustBand.newAccount ? look.label : tr.xtraTrustPill('${s.trust}', look.label);
  final checks = s.business ? tr.buy2CheckIdBusiness : s.verified ? tr.buy2CheckIdOnly : tr.buy2CheckIdNone;
  return tr.buy2CheckSellerLine(s.name, trust, checks);
}
