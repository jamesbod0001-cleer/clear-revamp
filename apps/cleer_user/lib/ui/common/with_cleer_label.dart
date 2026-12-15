import 'package:cleer/config/assets.gen.dart';
import 'package:flutter/material.dart';

/// A button's words with the Cleer logo in front ("Buy safely with Cleer"), drawn in the button's own colour.
/// It shrinks to fit a narrow button, so the brand is never cut off.
class WithCleerLabel extends StatelessWidget {
  const WithCleerLabel(this.text, {super.key, this.color, this.style});
  final String text;

  /// Defaults to the colour the button gives its label (so a switched-off button greys the logo too).
  final Color? color;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final st = DefaultTextStyle.of(context).style.merge(style);
    final ink = color ?? st.color ?? Colors.white;
    final size = st.fontSize ?? 14;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Assets.icons.cleerPrimaryLogo.svg(key: const ValueKey('with-cleer-logo'), height: size * 1.6, colorFilter: ColorFilter.mode(ink, BlendMode.srcIn)),
        SizedBox(width: size * .5),
        Text(text, maxLines: 1, softWrap: false, style: st.copyWith(color: ink)),
      ]),
    );
  }
}
