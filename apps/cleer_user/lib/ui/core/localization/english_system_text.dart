import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show CupertinoLocalizationEn, MaterialLocalizationEn, WidgetsLocalizationEn;
import 'package:intl/intl.dart' as intl;

// Text for Flutter's own widgets (date pickers, text selection menus, back buttons), in English only.
//
// Flutter has none of Cleer's other languages (Hausa, Igbo, Pidgin, Yoruba), so those already fell back to English.
// GlobalMaterialLocalizations.delegate and its two siblings carry about 80 languages, ~340 KB of the web app's main
// script, which must stay under 10 MB for the host to compress it (scripts/deploy-testing.sh). These build the same
// English classes the global delegates pick for Nigerian English, without the rest.
//
// Date formats use intl's built-in en_US data, which needs no loading. That is what Nigerian (en_NG) and every
// non-English phone got before. A phone set to British, Australian or similar English now also gets them.

const _en = 'en_US';

class EnglishMaterialLocalizationsDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const EnglishMaterialLocalizationsDelegate();
  static MaterialLocalizations? _cached;
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MaterialLocalizations> load(Locale locale) => SynchronousFuture(
    _cached ??= MaterialLocalizationEn(
      fullYearFormat: intl.DateFormat.y(_en),
      compactDateFormat: intl.DateFormat.yMd(_en),
      shortDateFormat: intl.DateFormat.yMMMd(_en),
      mediumDateFormat: intl.DateFormat.MMMEd(_en),
      longDateFormat: intl.DateFormat.yMMMMEEEEd(_en),
      yearMonthFormat: intl.DateFormat.yMMMM(_en),
      shortMonthDayFormat: intl.DateFormat.MMMd(_en),
      decimalFormat: intl.NumberFormat.decimalPattern(_en),
      twoDigitZeroPaddedFormat: intl.NumberFormat('00', _en),
    ),
  );
  @override
  bool shouldReload(EnglishMaterialLocalizationsDelegate old) => false;
}

class EnglishCupertinoLocalizationsDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  const EnglishCupertinoLocalizationsDelegate();
  static CupertinoLocalizations? _cached;
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<CupertinoLocalizations> load(Locale locale) => SynchronousFuture(
    _cached ??= CupertinoLocalizationEn(
      fullYearFormat: intl.DateFormat.y(_en),
      dayFormat: intl.DateFormat.d(_en),
      weekdayFormat: intl.DateFormat.E(_en),
      mediumDateFormat: intl.DateFormat.MMMEd(_en),
      singleDigitHourFormat: intl.DateFormat('HH', _en),
      singleDigitMinuteFormat: intl.DateFormat.m(_en),
      doubleDigitMinuteFormat: intl.DateFormat('mm', _en),
      singleDigitSecondFormat: intl.DateFormat.s(_en),
      decimalFormat: intl.NumberFormat.decimalPattern(_en),
    ),
  );
  @override
  bool shouldReload(EnglishCupertinoLocalizationsDelegate old) => false;
}

class EnglishWidgetsLocalizationsDelegate extends LocalizationsDelegate<WidgetsLocalizations> {
  const EnglishWidgetsLocalizationsDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<WidgetsLocalizations> load(Locale locale) => SynchronousFuture(const WidgetsLocalizationEn());
  @override
  bool shouldReload(EnglishWidgetsLocalizationsDelegate old) => false;
}
