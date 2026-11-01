import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

/// QR, share, website embed and "preview what buyers see". pubspec: qr_flutter, share_plus.
class PaymentLinkDetailScreen extends StatelessWidget {
  const PaymentLinkDetailScreen({super.key, required this.link});
  final PaymentLink link;

  String get embed => '<a href="${link.url}" class="cleer-pay">Pay safely with Cleer</a>\n<script src="${AppConfig.publicBaseUrl}/button.js" async></script>';

  @override
  Widget build(BuildContext context) {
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
              decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(16)),
              child: QrImageView(data: link.url, size: 140, eyeStyle: const QrEyeStyle(color: Colors.white), dataModuleStyle: const QrDataModuleStyle(color: Colors.white)),
            ),
            const Gap(14),
            Text(amount, style: context.typo.headlineSmall),
            Text(link.title, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
            const Gap(14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: context.color.grayComponent, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                PhosphorIcon(PhosphorIcons.lockSimple(PhosphorIconsStyle.bold), size: 16, color: context.color.green700),
                const Gap(8),
                Expanded(child: Text(link.url, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall)),
                TextButton(onPressed: () => copy(link.url, tr.linkCopied), child: Text(tr.copy)),
              ]),
            ),
            const Gap(10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => SharePlus.instance.share(ShareParams(text: tr.paySafelyWithCleerYourMoney('${link.url}'))),
                icon: PhosphorIcon(PhosphorIcons.shareNetwork(PhosphorIconsStyle.bold)),
                label: Text(tr.shareToWhatsappInstagram),
              ),
            ),
          ]),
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
            Center(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: context.color.secondary, foregroundColor: Colors.white, minimumSize: const Size(0, 46)),
                onPressed: null,
                icon: PhosphorIcon(PhosphorIcons.shieldCheck(PhosphorIconsStyle.fill), color: context.color.primary),
                label: Text(tr.paySafelyWithCleer),
              ),
            ),
            const Gap(12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.cFF0B0D1A, borderRadius: BorderRadius.circular(10)),
              child: SelectableText(embed, style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: AppColors.primaryBlueLight, height: 1.6)),
            ),
            const Gap(10),
            OutlinedButton.icon(
              onPressed: () => copy(embed, tr.embedCodeCopied),
              icon: PhosphorIcon(PhosphorIcons.code(PhosphorIconsStyle.bold)),
              label: Text(tr.copyEmbedCode),
            ),
          ]),
        ),
        const Gap(16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: context.color.secondary, foregroundColor: Colors.white),
          onPressed: () => PaymentLinkCheckoutRoute(handle: link.handle, slug: link.slug).push(context),
          icon: PhosphorIcon(PhosphorIcons.eye(PhosphorIconsStyle.bold)),
          label: Text(tr.previewWhatBuyersSee),
        ),
      ]),
    );
  }
}
