import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';

/// Wrap whatever sits on the navy brand colour ([AppColors.secondary]) in this.
///
/// The app theme is a light theme, so a plain button, icon, spinner, checkbox or text placed on navy
/// takes dark colours and cannot be seen. Inside [OnNavy] the same widgets take colours that read on
/// navy: white text and icons, mint links, white outlines, a mint main button, and disabled states
/// that are dimmer but still visible. A colour set on a widget itself still wins.
class OnNavy extends StatelessWidget {
  const OnNavy({super.key, required this.child});
  final Widget child;

  static const Color text = AppColors.white;
  static const Color secondaryText = AppColors.blue200;
  static const Color link = AppColors.primary;
  static const Color outline = AppColors.whiteA60;
  static const Color disabledContent = AppColors.whiteA53;
  static const Color disabledFill = AppColors.backgroundA12;

  static WidgetStateProperty<Color?> _states(Color normal, {Color disabled = disabledContent}) =>
      WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? disabled : normal);

  /// The theme used inside [OnNavy], for a route or sheet that is navy all over.
  static ThemeData themeOf(BuildContext context) {
    final base = Theme.of(context);
    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(onSurface: text, onSurfaceVariant: secondaryText, outline: outline, outlineVariant: AppColors.blue200A20),
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      iconTheme: base.iconTheme.copyWith(color: text),
      dividerTheme: base.dividerTheme.copyWith(color: AppColors.blue200A20),
      textButtonTheme: TextButtonThemeData(
        style: (base.textButtonTheme.style ?? const ButtonStyle()).copyWith(foregroundColor: _states(link), iconColor: _states(link)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: (base.outlinedButtonTheme.style ?? const ButtonStyle()).copyWith(
          foregroundColor: _states(text),
          iconColor: _states(text),
          side: WidgetStateProperty.resolveWith((s) => BorderSide(color: s.contains(WidgetState.disabled) ? AppColors.whiteA53 : outline)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: (base.filledButtonTheme.style ?? const ButtonStyle()).copyWith(
          backgroundColor: _states(AppColors.primary, disabled: disabledFill),
          foregroundColor: _states(AppColors.secondary),
          iconColor: _states(AppColors.secondary),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(style: ButtonStyle(foregroundColor: _states(text), iconColor: _states(text))),
      progressIndicatorTheme: base.progressIndicatorTheme.copyWith(
        color: AppColors.primary,
        linearTrackColor: disabledFill,
        circularTrackColor: Colors.transparent,
      ),
      checkboxTheme: CheckboxThemeData(
        side: const BorderSide(color: text, width: 2),
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.primary : Colors.transparent),
        checkColor: const WidgetStatePropertyAll(AppColors.secondary),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.primary : text),
      ),
      textSelectionTheme: base.textSelectionTheme.copyWith(cursorColor: AppColors.primary),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        fillColor: disabledFill,
        hintStyle: const TextStyle(color: outline),
        labelStyle: const TextStyle(color: secondaryText),
        helperStyle: const TextStyle(color: secondaryText),
        prefixIconColor: text,
        suffixIconColor: text,
      ),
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
