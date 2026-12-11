part of '../theme.dart';

abstract class _AppFontConstants {
  static const rethinkSans = "RethinkSans";

  /// Drawn when Rethink Sans has no glyph for a character: the naira sign and a few marks. Without it the web app
  /// downloads extra fonts from another server, which costs data and shows an empty box until they arrive.
  static const symbols = <String>["CleerSymbols"];
}

abstract class AppFontWeights {
  static const FontWeight regular = FontWeight.w400;
  static const FontWeight medium = FontWeight.w500;
  static const FontWeight semiBold = FontWeight.w600;
  static const FontWeight bold = FontWeight.w700;
}

abstract class AppFontSizes {
  static const double s12 = 12.0;
  static const double s14 = 14.0;
  static const double s16 = 16.0;
  static const double s20 = 20.0;
  static const double s24 = 24.0;
  static const double s28 = 28.0;
  static const double s32 = 32.0;
  static const double s40 = 40.0;
  static const double s64 = 64.0;
}
