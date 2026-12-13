import 'package:cleer/domain/providers/payment_link/pay_code_provider.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_common.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Opens the checkout for a link, telling it where the buyer came from.
void openLinkCheckout(BuildContext context, PaymentLink link, LinkChannel channel) =>
    PaymentLinkCheckoutRoute(handle: link.handle, slug: link.slug, c: channel.name).push(context);

/// PayBtn-5-Code: a buyer types the pay code from a video, picture or flyer. Public at /pay, no sign-up needed.
class PayCodeEntryScreen extends HookConsumerWidget {
  const PayCodeEntryScreen({super.key, this.initialCode});
  final String? initialCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = useTextEditingController(text: initialCode ?? '');
    useListenable(code);
    final found = useState<PaymentLink?>(null);
    final missing = useState(false);
    final busy = useState(false);
    final normal = normalizePayCode(code.text);

    Future<void> find() async {
      busy.value = true;
      missing.value = false;
      try {
        final l = await lookupPayCode(ref, normal);
        found.value = l;
        missing.value = l == null;
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    useEffect(() {
      if (initialCode != null && validPayCode(normalizePayCode(initialCode!))) Future.microtask(find);
      return null;
    }, const []);

    final chat = ref.watch(paymentConfigurationProvider).value?['whatsAppChat'] as String?;
    final l = found.value;
    final s = l?.seller;
    return FlowPage(
      title: tr.sellCodeTitle,
      listenText: tr.sellCodeSub,
      primaryKey: const Key('pay-code-primary'),
      primaryLabel: l != null ? tr.sellCodeContinue : tr.sellCodeFind,
      onPrimary: busy.value
          ? null
          : l != null
              ? () => openLinkCheckout(context, l, LinkChannel.code)
              : validPayCode(normal)
                  ? find
                  : null,
      children: [
        KitPill(tr.sellCodeNoSignUp, tone: KitTone.good, icon: PhosphorIconsBold.userCircleCheck),
        const Gap(10),
        FlowHeading(tr.sellCodeHeading, sub: tr.sellCodeSub),
        TextField(
          key: const Key('pay-code-field'),
          controller: code,
          textAlign: TextAlign.center,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9 -]')), LengthLimitingTextInputFormatter(12)],
          style: const TextStyle(fontFamily: 'monospace', fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: 8, color: AppColors.secondary),
          onChanged: (_) {
            if (found.value != null || missing.value) {
              found.value = null;
              missing.value = false;
            }
          },
          onSubmitted: (_) => validPayCode(normal) ? find() : null,
        ),
        const Gap(12),
        if (missing.value) KitBanner(key: const Key('pay-code-missing'), tone: KitTone.warn, text: tr.sellCodeNotFound),
        if (l != null) ...[
          KitBanner(tone: KitTone.good, text: tr.sellCodeFound),
          const Gap(10),
          PayCodeItemCard(title: l.title, amount: l.amount),
          const Gap(8),
          KitCard(
            key: const Key('pay-code-seller'),
            child: Row(children: [
              CircleAvatar(backgroundColor: AppColors.brandTint, child: Text((s?.business ?? s?.name ?? '?').characters.first, style: const TextStyle(color: AppColors.brandDeep))),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s?.business ?? s?.name ?? '', style: context.typo.titleSmall),
                  Text(
                    [if (s?.trust != null) tr.sellBuyerTrust('${s!.trust}', trustWord(s.trust)), tr.sellCodeCompleted('${s?.completed ?? 0}')].join(' · '),
                    style: context.typo.bodySmall.copyWith(color: AppColors.grey700),
                  ),
                ]),
              ),
            ]),
          ),
        ],
        const Gap(14),
        KitCard(
          key: const Key('pay-code-scan'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const QrScanScreen())),
          child: GuardCheckRow(title: tr.sellCodeScanTitle, subtitle: tr.sellCodeScanSub, tone: KitTone.info, icon: PhosphorIconsBold.qrCode),
        ),
        // PayBtn-5: send the code to Cleer on WhatsApp and get the same page back (only while Cleer answers there).
        if (chat != null) ...[
          const Gap(10),
          KitCard(
            key: const Key('pay-code-whatsapp'),
            onTap: () => launchUrl(Uri.https('wa.me', '/$chat', {'text': normal.isEmpty ? '' : normal}), mode: LaunchMode.externalApplication),
            child: GuardCheckRow(title: tr.sellCodeWhatsAppTitle, subtitle: tr.sellCodeWhatsAppSub, tone: KitTone.info, icon: PhosphorIconsBold.whatsappLogo),
          ),
        ],
      ],
    );
  }
}

/// The checkout address inside a pasted Cleer link (cleerpayments.com/p/tunde/headphones), or null when it isn't one.
({String handle, String slug})? cleerLinkTarget(String raw, String host) {
  final text = raw.trim();
  final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (uri == null || uri.host.toLowerCase() != host.toLowerCase()) return null;
  final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
  if (parts.length != 3 || parts.first != 'p') return null;
  return (handle: parts[1], slug: parts[2]);
}

/// QR-Scan: every Cleer QR is the seller's checkout link, so the phone's own camera opens it. A link read by
/// another app can be pasted here; the code can be typed instead.
class QrScanScreen extends HookConsumerWidget {
  const QrScanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pasted = useTextEditingController();
    useListenable(pasted);
    final target = cleerLinkTarget(pasted.text, AppConfig.publicHost);
    return FlowPage(
      title: tr.sellQrTitle,
      listenText: tr.sellQrBody,
      primaryKey: const Key('qr-open'),
      primaryLabel: tr.sellQrOpen,
      onPrimary: target == null
          ? null
          : () => context.push(Uri(path: PaymentLinkCheckoutRoute(handle: target.handle, slug: target.slug).location, queryParameters: {'c': LinkChannel.qr.name}).toString()),
      secondaryLabel: tr.sellQrTypeInstead,
      onSecondary: () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const PayCodeEntryScreen())),
      children: [
        const Center(child: KitIconBox(PhosphorIconsDuotone.qrCode, size: 72)),
        const Gap(12),
        FlowHeading(tr.sellQrHeading, sub: tr.sellQrBody),
        KitCard(
          child: Column(children: [
            GuardCheckRow(title: tr.sellQrStep1, subtitle: tr.sellQrStep1Sub, tone: KitTone.info, icon: PhosphorIconsFill.numberCircleOne),
            GuardCheckRow(title: tr.sellQrStep2, subtitle: tr.sellQrStep2Sub(AppConfig.publicHost), tone: KitTone.info, icon: PhosphorIconsFill.numberCircleTwo),
          ]),
        ),
        const Gap(12),
        TextField(
          key: const Key('qr-paste'),
          controller: pasted,
          decoration: InputDecoration(labelText: tr.sellQrPasteLabel, errorText: pasted.text.trim().isNotEmpty && target == null ? tr.sellQrNotCleer : null),
        ),
        const Gap(12),
        KitNote(text: tr.sellQrWeCheck),
      ],
    );
  }
}
