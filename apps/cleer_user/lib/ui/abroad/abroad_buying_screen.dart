import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';

const _cities = [('🇬🇧', 'London'), ('🇺🇸', 'Houston'), ('🇨🇦', 'Toronto')];

/// Start screen for buyers living abroad: two clear choices, both protected by escrow.
class AbroadBuyingScreen extends HookWidget {
  const AbroadBuyingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final city = useState(0);
    final (flag, cityName) = _cities[city.value];
    TextStyle t(double size, FontWeight w, Color c, {double h = 1.3, double ls = 0}) =>
        context.typo.bodyMedium.copyWith(fontSize: size, fontWeight: w, color: c, height: h, letterSpacing: ls);

    void notYet() => showModalBottomSheet<void>(
          context: context,
          backgroundColor: Colors.white,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
          builder: (sheet) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Shipping abroad is not open yet', style: t(18, FontWeight.w600, const Color(0xFF1C211C))),
                const Gap(6),
                Text(
                    'We are still setting up international couriers. For now you can buy from a Cleer seller and have it delivered to someone in Nigeria.',
                    style: t(14, FontWeight.w400, const Color(0xFF575C57), h: 1.5)),
                const Gap(16),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF030551),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    onPressed: () => Navigator.of(sheet).pop(),
                    child: Text('OK', style: t(16, FontWeight.w600, Colors.white)),
                  ),
                ),
              ]),
            ),
          ),
        );

    Widget steps(List<String> labels) => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: const Color(0xFFF6F7F9), borderRadius: BorderRadius.circular(10)),
          child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final (i, l) in labels.indexed) ...[
              if (i > 0) const PhosphorIcon(PhosphorIconsBold.arrowRight, size: 12, color: Color(0xFF9B9E9B)),
              Text(l, style: t(12, FontWeight.w400, const Color(0xFF424742))),
            ],
          ]),
        );

    Widget choice({
      required PhosphorIconData icon,
      required Color bg,
      required Color fg,
      required String title,
      required String sub,
      required List<String> flow,
      required String example,
      required VoidCallback onTap,
    }) =>
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE6E8EB))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
                    child: Center(child: PhosphorIcon(icon, size: 26, color: fg)),
                  ),
                  const Gap(12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: t(17, FontWeight.w600, const Color(0xFF1C211C))),
                      const Gap(2),
                      Text(sub, style: t(13, FontWeight.w400, const Color(0xFF575C57))),
                    ]),
                  ),
                  const Gap(12),
                  const PhosphorIcon(PhosphorIconsRegular.caretRight, size: 18, color: Color(0xFF9B9E9B)),
                ]),
                const Gap(12),
                steps(flow),
                const Gap(12),
                Text(example, style: t(12, FontWeight.w400, const Color(0xFF6D716D))),
              ]),
            ),
          ),
        );

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
              Row(children: [
                Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFE6E8EB))),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.of(context).maybePop(),
                    child: const SizedBox(
                        width: 40, height: 40, child: Center(child: PhosphorIcon(PhosphorIconsRegular.arrowLeft, size: 20, color: Color(0xFF1C211C)))),
                  ),
                ),
                const Spacer(),
                Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFE6E8EB))),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => city.value = (city.value + 1) % _cities.length,
                    child: SizedBox(
                      height: 40,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('$flag $cityName', style: t(12, FontWeight.w600, const Color(0xFF1C211C))),
                          const Gap(5),
                          const PhosphorIcon(PhosphorIconsRegular.caretDown, size: 12, color: Color(0xFF1C211C)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ]),
              const Gap(18),
              Text('Living abroad? Buy from Nigeria without the fear.',
                  style: t(28, FontWeight.w600, const Color(0xFF1C211C), h: 1.12, ls: -.56)),
              const Gap(6),
              Text('Choose what you want to do.', style: t(14, FontWeight.w400, const Color(0xFF575C57), h: 1.5)),
              const Gap(18),
              choice(
                icon: PhosphorIconsDuotone.houseLine,
                bg: const Color(0xFFEEFDF3),
                fg: const Color(0xFF005833),
                title: 'Send something to family',
                sub: "It's delivered to them in Nigeria",
                flow: const ['You pay', 'Family receives', 'They confirm', 'Seller paid'],
                example: 'e.g. a fridge for Mum, a phone for your brother',
                onTap: () => const NearbyStorefrontsRoute().push(context),
              ),
              const Gap(18),
              choice(
                icon: PhosphorIconsDuotone.airplaneTilt,
                bg: const Color(0xFFEBF1FC),
                fg: const Color(0xFF030551),
                title: 'Ship Nigerian goods to me',
                sub: 'Delivered to your door in $cityName',
                flow: const ['You pay', 'Shipper checks box', 'You receive', 'Seller paid'],
                example: 'e.g. egusi, ogbono, crayfish, stockfish',
                onTap: notYet,
              ),
              const Gap(18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: const Color(0xFF030551), borderRadius: BorderRadius.circular(14)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 22, color: Color(0xFF60E491)),
                  const Gap(10),
                  Expanded(
                    child: Text(
                        'Your money waits safely at our partner bank. The seller is only paid when the item arrives as promised. If not, you get it back.',
                        style: t(13, FontWeight.w400, const Color(0xFFE2E3E4), h: 1.5)),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
