// Import icons from here, not package:phosphor_flutter/phosphor_flutter.dart. The package's barrel and
// widget reference every icon in every style, which stops the web build from trimming the icon fonts
// (about 1 MB of extra download on first load). Only the styles the apps use are exported.
// ignore_for_file: implementation_imports
import 'package:flutter/material.dart';
import 'duotone_layers.dart';

export 'package:phosphor_flutter/src/phosphor_icons_bold.dart';
export 'package:phosphor_flutter/src/phosphor_icons_duotone.dart' show PhosphorIconsDuotone;
export 'package:phosphor_flutter/src/phosphor_icons_fill.dart';
export 'package:phosphor_flutter/src/phosphor_icons_regular.dart';

typedef PhosphorIconData = IconData;

/// Same API as the package's PhosphorIcon: draws two-tone icons with their faint background layer.
class PhosphorIcon extends Icon {
  const PhosphorIcon(
    super.icon, {
    super.key,
    super.size,
    super.fill,
    super.weight,
    super.grade,
    super.opticalSize,
    super.color,
    super.shadows,
    super.semanticLabel,
    super.textDirection,
    this.duotoneSecondaryOpacity = 0.20,
    this.duotoneSecondaryColor,
  });

  final double duotoneSecondaryOpacity;
  final Color? duotoneSecondaryColor;

  @override
  Widget build(BuildContext context) {
    final secondary = icon?.fontFamily == 'PhosphorDuotone' ? duotoneLayers[icon!.codePoint] : null;
    if (secondary == null) return super.build(context);
    return Stack(
      alignment: Alignment.center,
      children: [
        Opacity(
          opacity: duotoneSecondaryOpacity,
          child: Icon(secondary, size: size, color: duotoneSecondaryColor ?? color, textDirection: textDirection),
        ),
        super.build(context),
      ],
    );
  }
}
