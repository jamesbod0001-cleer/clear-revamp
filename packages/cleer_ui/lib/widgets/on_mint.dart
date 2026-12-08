import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';

/// Wrap whatever sits on a mint hero card ([AppColors.heroGradient]) in this.
///
/// The hero is solid royal blue, so everything on it is white: text, icons, links and outlines. The main
/// button on it is the app's usual mint with navy text. Inner tiles and chips use [AppColors.onHeroTile]
/// (white, see-through). A colour set on a widget itself still wins.
/// (The name is from the earlier mint theme; it means "on the hero colour".)
class OnMint extends StatelessWidget {
  const OnMint({super.key, required this.child});
  final Widget child;

  static const Color text = AppColors.onHero;
  static const Color secondaryText = AppColors.onHeroSoft;
  static const Color tile = AppColors.onHeroTile;
  static const Color outline = AppColors.onHeroLine;
  static const Color disabledContent = AppColors.onHeroDisabled;

  static WidgetStateProperty<Color?> _states(Color normal, {Color disabled = disabledContent}) =>
      WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? disabled : normal);

  static ThemeData themeOf(BuildContext context) {
    final base = Theme.of(context);
    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(onSurface: text, onSurfaceVariant: secondaryText, outline: outline),
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      iconTheme: base.iconTheme.copyWith(color: text),
      dividerTheme: base.dividerTheme.copyWith(color: AppColors.onHeroFaint),
      textButtonTheme: TextButtonThemeData(
        style: (base.textButtonTheme.style ?? const ButtonStyle()).copyWith(foregroundColor: _states(text), iconColor: _states(text)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: (base.outlinedButtonTheme.style ?? const ButtonStyle()).copyWith(
          foregroundColor: _states(text),
          iconColor: _states(text),
          side: WidgetStateProperty.resolveWith((s) => BorderSide(color: s.contains(WidgetState.disabled) ? disabledContent : outline)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: (base.filledButtonTheme.style ?? const ButtonStyle()).copyWith(
          backgroundColor: _states(AppColors.primary, disabled: AppColors.onHeroFaint),
          foregroundColor: _states(AppColors.secondary, disabled: AppColors.onHeroDisabled),
          iconColor: _states(AppColors.secondary, disabled: AppColors.onHeroDisabled),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(style: ButtonStyle(foregroundColor: _states(text), iconColor: _states(text))),
      progressIndicatorTheme: base.progressIndicatorTheme.copyWith(color: AppColors.onHero, linearTrackColor: AppColors.onHeroFaint, circularTrackColor: Colors.transparent),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: themeOf(context),
        child: IconTheme.merge(
          data: const IconThemeData(color: text),
          child: DefaultTextStyle.merge(style: const TextStyle(color: text), child: child),
        ),
      );
}

/// The mint hero card: the one strongly coloured surface on a screen (balance, profile, shop header, summaries).
class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.radius = 20});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  static BoxDecoration decoration({double radius = 20}) => BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [BoxShadow(color: AppColors.heroShadow, blurRadius: 18, offset: Offset(0, 8))],
      );

  @override
  Widget build(BuildContext context) => Container(padding: padding, decoration: decoration(radius: radius), child: OnMint(child: child));
}
