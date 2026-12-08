import 'package:cleer/ui/core/widgets/dead_end.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/ui/payment_links/widgets/pay_via_cleer_guide.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';

/// QR, share, website embed and "preview what buyers see". pubspec: qr_flutter, share_plus.
class PaymentLinkDetailScreen extends HookConsumerWidget {
  const PaymentLinkDetailScreen({super.key, required this.link});
  final PaymentLink link;

  String get embed => payButtonEmbed(link.url);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final changing = useState(false);
    final active = useState(link.active);
    void copy(String text, String msg) {
      Clipboard.setData(ClipboardData(text: text));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }

    final amount = link.amount == null ? tr.buyerSetsAmount : '₦${NumberFormat('#,##0').format(link.amount)}';
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.paymentLink), backgroundColor: AppColors.surfaceMuted),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: context.color.outline)),
          child: Column(children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(16)),
              child: QrImageView(data: link.url, size: 140, eyeStyle: const QrEyeStyle(color: AppColors.secondary), dataModuleStyle: const QrDataModuleStyle(color: AppColors.secondary)),
            ),
            const Gap(14),
            Text(amount, style: context.typo.headlineSmall),
            if (link.monthlyRetainer) Text(tr.businessMonthlyRetainer),
            Text(link.title, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
            const Gap(14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: context.color.grayComponent, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                PhosphorIcon(PhosphorIconsBold.lockSimple, size: 16, color: context.color.green700),
                const Gap(8),
                Expanded(child: Text(link.url, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall)),
                TextButton(onPressed: () => copy(link.url, tr.linkCopied), child: Text(tr.copy)),
              ]),
            ),
            const Gap(10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => shareText(context, tr.paySafelyWithCleerYourMoney('${link.url}')),
                icon: PhosphorIcon(PhosphorIconsBold.shareNetwork),
                label: Text(tr.shareToWhatsappInstagram),
              ),
            ),
          ]),
        ),
        SwitchListTile.adaptive(
            value: active.value,
            title: Text(link.monthlyRetainer ? tr.businessRetainerLinkActive : tr.payLinkActiveTitle),
            subtitle: Text(link.monthlyRetainer ? tr.businessRetainerSellerHelp : tr.payLinkActiveHelp),
            onChanged: changing.value ? null : (value) async {
              if (changing.value) return;
              changing.value = true;
              try {
                await ref.read(userPaymentLinksProvider.notifier).setActive(link.id, value);
                if (context.mounted) active.value = value;
              } catch (error) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(failureText(error))),
                );
              } finally {
                if (context.mounted) changing.value = false;
              }
            },
          ),
        const Gap(20),
        Text(tr.addToYourWebsiteOrAd, style: context.typo.titleMedium),
        const Gap(12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.color.outline)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr.buttonPreview, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
            const Gap(8),
            // Drawn the same way Cleer's button script draws it on the seller's site.
            const Center(child: PayWithCleerButton()),
            const Gap(12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.cFF0B0D1A, borderRadius: BorderRadius.circular(10)),
              child: SelectableText(embed, style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: AppColors.primaryBlueLight, height: 1.6)),
            ),
            const Gap(10),
            OutlinedButton.icon(
              onPressed: () => copy(embed, tr.embedCodeCopied),
              icon: PhosphorIcon(PhosphorIconsBold.code),
              label: Text(tr.copyEmbedCode),
            ),
            const Gap(8),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.secondary, minimumSize: const Size(0, 46)),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PayViaCleerGuideScreen(link: link))),
              icon: PhosphorIcon(PhosphorIconsBold.listNumbers),
              label: Text(tr.payGuideOpen),
            ),
          ]),
        ),
        const Gap(16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.secondary),
          onPressed: () => PaymentLinkCheckoutRoute(handle: link.handle, slug: link.slug).push(context),
          icon: PhosphorIcon(PhosphorIconsBold.eye),
          label: Text(tr.previewWhatBuyersSee),
        ),
      ]),
    );
  }
}

/// The detail page opened by its address (a reload, a bookmark or a pasted link), where the link is not handed over in
/// memory. It waits only while the list is loading; a failed request offers a retry, and a link that isn't in this
/// account's list says so and leads back to Payment links.
class PaymentLinkDetailLoader extends ConsumerWidget {
  const PaymentLinkDetailLoader({super.key, required this.linkId});
  final String linkId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(userPaymentLinksProvider);
    final link = result.value?.where((l) => l.id == linkId).firstOrNull;
    if (link != null) return PaymentLinkDetailScreen(link: link);
    final Widget body;
    if (result.hasError) {
      body = RequestFailureView(error: result.error!, onRetry: () => ref.invalidate(userPaymentLinksProvider));
    } else if (!result.hasValue) {
      body = const Center(child: CircularProgressIndicator(color: AppColors.brandDeep));
    } else {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr.paymentLinkNotFoundTitle, textAlign: TextAlign.center, style: context.typo.titleLarge),
            const Gap(8),
            Text(tr.paymentLinkNotFoundBody, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
            const Gap(18),
            DeadEndAction(label: tr.backToPaymentLinks, filled: true, onPressed: () => PaymentLinksRoute().go(context)),
          ]),
        ),
      );
    }
    return Scaffold(appBar: AppBar(title: Text(tr.paymentLinks)), body: body);
  }
}
