import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';

/// App text for the device's language, available anywhere, including helpers with no BuildContext.
AppLocalizations get tr {
  final locale = appLocaleOverride ?? PlatformDispatcher.instance.locale;
  return AppLocalizations.delegate.isSupported(locale) ? lookupAppLocalizations(locale) : lookupAppLocalizations(const Locale('en'));
}
