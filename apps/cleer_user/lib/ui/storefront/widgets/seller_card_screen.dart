import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// "Seller card that can't be copied": one link for the Instagram bio. The figures come only from finished
/// Cleer deals, and anyone opening a look-alike link sees a red "Not a Cleer seller" warning instead.
class SellerCardScreen extends ConsumerWidget {
  const SellerCardScreen({super.key});

  static const _sample = Storefront(id: 'sample', ownerId: 'sample', handle: 'adaeze', name: 'Adaeze Styles', status: 'LIVE', city: 'Lagos', instagram: 'adaeze.styles');
  static const _sampleProfile = SellerProfile(verified: true, completed: 214, disputedPercent: 0.9, avgDeliveryDays: 2);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final store = guest ? _sample : ref.watch(myStorefrontProvider).value;
    final loading = !guest && ref.watch(myStorefrontProvider).isLoading;
    final profile = guest ? _sampleProfile : (store == null ? const SellerProfile() : ref.watch(sellerProfileProvider(store.handle)).value ?? const SellerProfile());
    TextStyle t(double size, {FontWeight w = FontWeight.w400, Color c = const Color(0xFFFAFAFA), double? h}) => TextStyle(fontSize: size, fontWeight: w, color: c, height: h);
    void toast(String m) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));

    return Scaffold(
      backgroundColor: const Color(0xFF030551),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                child: Row(children: [
                  InkResponse(onTap: () => Navigator.of(context).maybePop(), radius: 22, child: const PhosphorIcon(PhosphorIconsRegular.x, size: 22, color: Color(0xFFFAFAFA))),
                  const SizedBox(width: 12),
                  Text('Your seller card', style: t(17, w: FontWeight.w600)),
                ]),
              ),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator(color: Color(0xFF60E491)))
                    : store == null
                        ? Center(child: Padding(padding: const EdgeInsets.all(32), child: Text('Open your storefront first. Your seller card is made from your shop and your finished Cleer deals.', textAlign: TextAlign.center, style: t(14, c: const Color(0xFFC2CBDE), h: 1.5))))
                        : _body(context, store, profile, t, toast),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, Storefront s, SellerProfile p, TextStyle Function(double, {FontWeight w, Color c, double? h}) t, void Function(String) toast) {
    final host = Uri.tryParse(AppConfig.publicBaseUrl)?.host ?? 'cleer.ng';
    final shown = '$host/s/${s.handle}';
    final initials = s.name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
    final ig = (s.instagram ?? '').replaceAll('@', '').trim();
    String pct(double v) => '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)}%';
    String days(double v) => v < 1 ? 'Same day' : '${v.round()} day${v.round() == 1 ? '' : 's'}';
    final stats = [
      ('${p.completed}', 'deals done'),
      (p.disputedPercent == null ? '—' : pct(p.disputedPercent!), 'disputed'),
      (p.avgDeliveryDays == null ? '—' : days(p.avgDeliveryDays!), 'avg. delivery'),
    ];
    Widget chip(IconData icon, String label, Color fg, Color bg) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            PhosphorIcon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
          ]),
        );
    void copy() {
      Clipboard.setData(ClipboardData(text: s.url));
      toast('Link copied');
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: const Color(0xFFFAFAFA), borderRadius: BorderRadius.circular(24), boxShadow: const [BoxShadow(color: Color(0x80000010), blurRadius: 60, offset: Offset(0, 30), spreadRadius: -20)]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: Color(0xFFC0DFFF), shape: BoxShape.circle),
                child: Text(initials.isEmpty ? '?' : initials, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF030551))),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFF1C211C))),
                  Text(['@${ig.isEmpty ? s.handle : ig}', if ((s.city ?? '').trim().isNotEmpty) s.city!.trim()].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xFF4E6A98))),
                ]),
              ),
              Assets.icons.cleerPrimaryLogo.svg(height: 26, colorFilter: const ColorFilter.mode(Color(0xFF030551), BlendMode.srcIn)),
            ]),
            const SizedBox(height: 16),
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (p.verified) chip(PhosphorIconsFill.identificationCard, 'ID verified', const Color(0xFF1F8A4C), const Color(0xFFE3F8EB)),
              if (s.isRegisteredBusiness) chip(PhosphorIconsFill.buildings, 'CAC registered', const Color(0xFF365287), const Color(0xFFE6EEFB)),
              // The handle is the seller's own entry, so the card says what it is rather than "linked".
              if (ig.isNotEmpty) chip(PhosphorIconsFill.instagramLogo, 'Instagram @$ig', const Color(0xFF365287), const Color(0xFFE6EEFB)),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              for (final (i, st) in stats.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0xFFF2F4F8), borderRadius: BorderRadius.circular(12)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(st.$1, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Color(0xFF030551)))),
                      const SizedBox(height: 2),
                      Text(st.$2, style: const TextStyle(fontSize: 12, color: Color(0xFF4E6A98))),
                    ]),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 16),
            InkWell(
              onTap: copy,
              borderRadius: BorderRadius.circular(12),
              child: CustomPaint(
                painter: _DashedBorder(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(children: [
                    const PhosphorIcon(PhosphorIconsBold.link, size: 16, color: Color(0xFF365287)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(shown, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'JetBrains Mono', fontSize: 13, color: Color(0xFF1C211C)))),
                    const Text('Copy', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF365287))),
                  ]),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0x0FFAFAFA), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x29C2CBDE))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 22, color: Color(0xFF60E491)),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(style: t(13, c: const Color(0xFFC2CBDE), h: 1.5), children: const [
                  TextSpan(text: 'Copycat pages can steal your photos, not this card. Buyers who open a fake link see a red '),
                  TextSpan(text: '"Not a Cleer seller"', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFFAFAFA))),
                  TextSpan(text: ' warning.'),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 28),
        Material(
          color: const Color(0xFF60E491),
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: s.url));
              toast('Link copied. Paste it as the link in your Instagram bio.');
              await launchUrl(Uri.parse('https://www.instagram.com/accounts/edit/'), mode: LaunchMode.externalApplication);
            },
            child: const SizedBox(
              height: 54,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                PhosphorIcon(PhosphorIconsBold.instagramLogo, size: 18, color: Color(0xFF04190C)),
                SizedBox(width: 8),
                Text('Add to Instagram bio', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFF04190C))),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0x59FAFAFA))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => SharePlus.instance.share(ShareParams(text: 'Buy from ${s.name} safely on Cleer. Your money is held until you get your order: ${s.url}')),
            child: SizedBox(
              height: 50,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const PhosphorIcon(PhosphorIconsBold.whatsappLogo, size: 18, color: Color(0xFFFAFAFA)),
                const SizedBox(width: 8),
                Text('Share on WhatsApp status', style: t(15, w: FontWeight.w600)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _DashedBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFC2CBDE)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)));
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 8) {
        canvas.drawPath(metric.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
