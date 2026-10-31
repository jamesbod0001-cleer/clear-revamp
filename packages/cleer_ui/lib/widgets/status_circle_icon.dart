import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/generated/assets.gen.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:flutter/material.dart';

enum StatusIconType {
  error,
  warning,          // formerly errorFlag
  secured,
  success,
  successSecondary, // formerly successOutlined
  agreement,        // formerly handshake
  notification,     // formerly bellRinging
  unknown,          // formerly questionMark
}

class StatusCircleIcon extends StatelessWidget {
  const StatusCircleIcon({super.key, required this.type, this.dimension});

  final StatusIconType type;
  final double? dimension;

  @override
  Widget build(BuildContext context) {
    // Resolve styling based on the type
    final double defaultDim = dimension ?? Dimens.size.s100;

    // Agreement (handshake) uses s50 (50%), Warning (errorFlag) uses s80 (80%), others use s60 (60%)
    final double iconScale = type == StatusIconType.agreement
        ? 0.5
        : type == StatusIconType.warning
        ? 0.8
        : 0.6;
    final double iconDim = (defaultDim * iconScale);

    return Container(
      width: defaultDim,
      height: defaultDim,
      alignment: Alignment.center,
      decoration: _getDecoration(context),
      child: _getIcon(iconDim),
    );
  }

  BoxDecoration _getDecoration(BuildContext context) {
    switch (type) {
      case StatusIconType.error:
        return BoxDecoration(
          color: AppColors.cFFF11010.withValues(alpha: .07),
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.cFF933B3B.withValues(alpha: .1),
            width: Dimens.size.s2,
          ),
        );
      case StatusIconType.warning:
        return BoxDecoration(
          color: context.color.errorLight,
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.redBorder,
            width: Dimens.size.s1,
          ),
        );
      case StatusIconType.secured:
      case StatusIconType.agreement:
      case StatusIconType.unknown: // Grouped: Blue Border/White Fill
        return BoxDecoration(
          color: context.color.white,
          shape: BoxShape.circle,
          border: Border.all(
            color: context.color.blue800.withValues(alpha: .1),
            width: Dimens.size.s2,
          ),
        );
      case StatusIconType.success:
        return const BoxDecoration(
          color: AppColors.cFF007443,
          shape: BoxShape.circle,
        );
      case StatusIconType.successSecondary:
        return BoxDecoration(
          color: context.color.white,
          shape: BoxShape.circle,
          border: Border.all(
            color: context.color.green700.withValues(alpha: .1),
            width: Dimens.size.s2,
          ),
        );
      case StatusIconType.notification:
        return BoxDecoration(
          color: context.color.white,
          shape: BoxShape.circle,
          border: Border.all(
            color: context.color.green700.withValues(alpha: .10),
            width: Dimens.size.s2,
          ),
        );
    }
  }

  Widget _getIcon(double size) {
    switch (type) {
      case StatusIconType.error:
        return Assets.images.x.image(height: size);
      case StatusIconType.warning:
        return Assets.images.errorFlag.image(height: size);
      case StatusIconType.secured:
        return Assets.images.shield.image(height: size);
      case StatusIconType.success:
      case StatusIconType.successSecondary:
        return Assets.images.checkmark.image(height: size);
      case StatusIconType.agreement:
        return Assets.images.handshake.image(height: size);
      case StatusIconType.notification:
        return Assets.images.bellRinging.image(height: size);
      case StatusIconType.unknown:
        return Assets.images.questionMark.image(height: size);
    }
  }
}