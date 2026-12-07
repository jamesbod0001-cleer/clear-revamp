import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';

/// An action card on a deal: a white card with a hairline border and a mint left edge. Its content is dark text on
/// white, and its one main button is the theme's mint button.
class EmphasizedActionCard extends StatelessWidget {
  const EmphasizedActionCard({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(Dimens.radius.r12),
      ),
      child: Stack(
        children: [
          // A Stack, not an IntrinsicHeight row: some cards hold a LayoutBuilder, which cannot be measured that way.
          const Positioned(left: 0, top: 0, bottom: 0, width: 4, child: ColoredBox(color: AppColors.primary)),
          Padding(
            padding: EdgeInsets.fromLTRB(Dimens.padding.p16 + 4, Dimens.padding.p16, Dimens.padding.p16, Dimens.padding.p16),
            child: child,
          ),
        ],
      ),
    );
  }
}
