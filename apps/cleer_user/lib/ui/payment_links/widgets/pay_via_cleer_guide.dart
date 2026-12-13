import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/common/cleer_kit.dart' show KitSegments;
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:url_launcher/url_launcher.dart';

/// How the button looks on a seller's site. Mint is the default the boards show; navy is the dark one; small fits tight spaces.
enum PayButtonStyle {
  mint('data-theme="mint"'),
  navy(''),
  small('data-size="small"');

  const PayButtonStyle(this.attribute);

  /// The attribute Cleer's button script reads (`web/button.js`); navy is its plain look.
  final String attribute;
}

/// Code for a seller's website: the link plus Cleer's button script, which draws the branded button.
String payButtonEmbed(String url, {PayButtonStyle style = PayButtonStyle.mint}) {
  final attr = style.attribute.isEmpty ? '' : ' ${style.attribute}';
  return '<a href="$url" class="cleer-pay"$attr>Pay safely with Cleer</a>\n<script src="${AppConfig.publicBaseUrl}/button.js" async></script>';
}

/// For places that block scripts: a plain image linked to the payment link.
String payButtonImageEmbed(String url) =>
    '<a href="$url"><img src="${AppConfig.publicBaseUrl}/pay-with-cleer.png" alt="Pay safely with Cleer" width="300" height="56"></a>';

/// The button exactly as Cleer's script draws it on a seller's site, in the style the seller picked.
class PayWithCleerButton extends StatelessWidget {
  const PayWithCleerButton({super.key, this.onTap, this.label, this.style = PayButtonStyle.navy});
  final VoidCallback? onTap;
  final String? label;
  final PayButtonStyle style;
  @override
  Widget build(BuildContext context) {
    final mint = style == PayButtonStyle.mint;
    final small = style == PayButtonStyle.small;
    final ink = mint ? AppColors.secondary : Colors.white;
    return Material(
        color: mint ? AppColors.primary : AppColors.secondary,
        borderRadius: BorderRadius.circular(small ? 10 : 12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: small ? const EdgeInsets.symmetric(horizontal: 16, vertical: 10) : const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Assets.icons.cleerPrimaryLogo.svg(height: small ? 18 : 22, colorFilter: ColorFilter.mode(mint ? AppColors.secondary : AppColors.primary, BlendMode.srcIn)),
              const Gap(10),
              Text(label ?? tr.paySafelyWithCleer, style: TextStyle(fontSize: small ? 14 : 16, fontWeight: FontWeight.w600, height: 1.2, color: ink)),
            ]),
          ),
        ),
      );
  }
}

/// Step-by-step: where to put "Pay via Cleer" (site, bio, WhatsApp, ads, print), each with a one-tap copy.
class PayViaCleerGuideScreen extends StatefulWidget {
  const PayViaCleerGuideScreen({super.key, required this.link});
  final PaymentLink link;

  @override
  State<PayViaCleerGuideScreen> createState() => _PayViaCleerGuideScreenState();
}

class _PayViaCleerGuideScreenState extends State<PayViaCleerGuideScreen> {
  PayButtonStyle _style = PayButtonStyle.mint;

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    void copy(String text, String msg) {
      Clipboard.setData(ClipboardData(text: text));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }

    final url = link.url;
    final host = AppConfig.publicHost;
    final caption = tr.payGuideBioCaption(url);
    final steps = <(IconData, String, String, List<Widget>)>[
      (PhosphorIconsFill.globe, tr.payGuideWebTitle, tr.payGuideWebBody, [
        _Code(payButtonEmbed(url, style: _style), key: const Key('pay-guide-code')),
        KitSegments<PayButtonStyle>(
          key: const Key('pay-guide-style'),
          items: [
            (PayButtonStyle.mint, tr.payGuideStyleMint, null),
            (PayButtonStyle.navy, tr.payGuideStyleNavy, null),
            (PayButtonStyle.small, tr.payGuideStyleSmall, null),
          ],
          value: _style,
          onChanged: (v) => setState(() => _style = v),
        ),
        _Action(tr.payGuideWebCopy, PhosphorIconsBold.code, () => copy(payButtonEmbed(url, style: _style), tr.embedCodeCopied)),
      ]),
      (PhosphorIconsFill.image, tr.payGuideImgTitle, tr.payGuideImgBody, [
        _Action(tr.payGuideImgCopy, PhosphorIconsBold.copy, () => copy(payButtonImageEmbed(url), tr.payGuideImageCopied)),
        _Action(tr.payGuideImgOpen, PhosphorIconsBold.arrowSquareOut, () => launchUrl(Uri.parse('${AppConfig.publicBaseUrl}/pay-with-cleer.png'), mode: LaunchMode.externalApplication)),
      ]),
      (PhosphorIconsFill.instagramLogo, tr.payGuideBioTitle, tr.payGuideBioBody, [
        _Action(tr.copyLink, PhosphorIconsBold.link, () => copy(url, tr.linkCopied)),
        _Action(tr.payGuideBioCopy, PhosphorIconsBold.textAa, () => copy(caption, tr.payGuideCaptionCopied)),
      ]),
      (PhosphorIconsFill.whatsappLogo, tr.payGuideWaTitle, tr.payGuideWaBody, [
        _Action(tr.payGuideWaShare, PhosphorIconsBold.shareNetwork, () => shareOnWhatsApp(context, caption)),
      ]),
      (PhosphorIconsFill.megaphone, tr.payGuideAdsTitle, tr.payGuideAdsBody, [
        _Action(tr.payGuideAdsCopy, PhosphorIconsBold.link, () => copy(url, tr.linkCopied)),
      ]),
      (PhosphorIconsFill.qrCode, tr.payGuidePrintTitle, tr.payGuidePrintBody, const []),
    ];
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.payGuideTitle), backgroundColor: AppColors.surfaceMuted),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Text(tr.payGuideIntro, style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey800)),
            const Gap(14),
            Center(child: PayWithCleerButton(style: _style, onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication))),
            const Gap(18),
            for (final (i, s) in steps.indexed)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(10)),
                      child: Center(child: PhosphorIcon(s.$1, size: 18, color: AppColors.secondary)),
                    ),
                    const Gap(12),
                    Expanded(child: Text('${i + 1}. ${s.$2}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000))),
                  ]),
                  const Gap(8),
                  Text(s.$3, style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.grey700)),
                  if (s.$4.isNotEmpty) const Gap(10),
                  ...[for (final w in s.$4) Padding(padding: const EdgeInsets.only(top: 6), child: w)],
                ]),
              ),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 16, color: AppColors.success),
              const Gap(8),
              Expanded(child: Text(tr.payGuideSafety(host), style: const TextStyle(fontSize: 12, height: 1.45, color: AppColors.grey700))),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Code extends StatelessWidget {
  const _Code(this.code, {super.key});
  final String code;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.cFF0B0D1A, borderRadius: BorderRadius.circular(10)),
        child: SelectableText(code, style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: AppColors.primaryBlueLight, height: 1.6)),
      );
}

class _Action extends StatelessWidget {
  const _Action(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
        onPressed: onTap,
        icon: PhosphorIcon(icon, size: 16),
        label: Text(label),
      );
}
