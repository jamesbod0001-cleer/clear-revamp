// Page shell used by the prototype's inner screens: grey page, white back button, title with a small subtitle.
import 'package:cleer/ui/business/tools/proto_kit.dart' show pt, w6;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

abstract final class PP {
  static const page = AppColors.surfaceMuted, line = AppColors.border, hair = AppColors.surfaceSoft, ink = AppColors.grey1000;
  static const grey = AppColors.grey600, grey2 = AppColors.grey500, text = AppColors.grey800, body = AppColors.grey700, soft = AppColors.grayComponent;
  static const navy = AppColors.secondary, mint = AppColors.primary, greenInk = AppColors.green1000, greenBg = AppColors.successLight, greenDark = AppColors.success, green = AppColors.green700;
  static const blueBg = AppColors.infoLight, blue = AppColors.blue700, navyText = AppColors.onHeroSoft, brand = AppColors.brandDeep, brandTint = AppColors.brandTint, redBg = AppColors.errorLight, red = AppColors.error;
}

class ProtoPage extends StatelessWidget {
  const ProtoPage({super.key, required this.title, this.subtitle, required this.children, this.gap = 18, this.onRefresh});
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final double gap;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top > 0 ? 12 : 16, 16, 28),
      children: [
        Row(children: [
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: PP.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).maybePop(),
              child: const SizedBox(width: 40, height: 40, child: Center(child: PhosphorIcon(PhosphorIconsRegular.arrowLeft, size: 20, color: PP.ink))),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: pt(20, w: w6, c: PP.ink, ls: -.01)),
              if (subtitle != null) Text(subtitle!, style: pt(12, c: PP.grey)),
            ]),
          ),
        ]),
        for (final c in children) ...[SizedBox(height: gap), c],
      ],
    );
    return Scaffold(
      backgroundColor: PP.page,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list),
          ),
        ),
      ),
    );
  }
}

/// White rounded card with a hairline border.
class ProtoCard extends StatelessWidget {
  const ProtoCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 18, this.border = PP.line, this.borderWidth = 1, this.onTap, this.color = Colors.white});
  final Widget child;
  final EdgeInsets padding;
  final double radius, borderWidth;
  final Color border, color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: border, width: borderWidth)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      );
}

/// Full-width button with the prototype's sizes.
class ProtoButton extends StatelessWidget {
  const ProtoButton(this.label, {super.key, this.icon, this.onTap, this.bg = PP.navy, this.fg = AppColors.background, this.height = 52, this.radius = 14, this.size = 15, this.border});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color bg, fg;
  final Color? border;
  final double height, radius, size;
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? .55 : 1,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: border == null ? BorderSide.none : BorderSide(color: border!)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (icon != null) ...[PhosphorIcon(icon!, size: size + 2, color: fg), const SizedBox(width: 8)],
                  Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(size, w: w6, c: fg))),
                ]),
              ),
            ),
          ),
        ),
      );
}
