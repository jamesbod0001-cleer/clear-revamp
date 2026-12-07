import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';

/// A thin light outline around a picture button (Skip, Call) on a navy card.
///
/// The pictures are dark blue with a faint edge, about 1.5 to 1 against navy, so the button's shape could not be
/// seen. The outline follows the picture exactly: [aspectRatio] is the picture's width over its height and
/// [radiusFactor] its corner radius as a share of its height (0.5 for a pill). The picture file is not changed.
class PictureButtonOutline extends StatelessWidget {
  const PictureButtonOutline({super.key, required this.height, required this.aspectRatio, required this.radiusFactor, required this.child});

  /// skip_button.png is 272 x 184 with a 30 px corner.
  const PictureButtonOutline.skip({super.key, required this.height, required this.child})
      : aspectRatio = 272 / 184,
        radiusFactor = 30 / 184;

  /// call_button.png is 260 x 112 with fully round ends.
  const PictureButtonOutline.call({super.key, required this.height, required this.child})
      : aspectRatio = 260 / 112,
        radiusFactor = 0.5;

  final double height, aspectRatio, radiusFactor;
  final Widget child;

  static const Color color = AppColors.whiteA60;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Center(
          child: AspectRatio(
            aspectRatio: aspectRatio,
            child: LayoutBuilder(
              builder: (context, box) => DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border.all(color: color),
                  borderRadius: BorderRadius.circular(box.maxHeight * radiusFactor),
                ),
                child: child,
              ),
            ),
          ),
        ),
      );
}
