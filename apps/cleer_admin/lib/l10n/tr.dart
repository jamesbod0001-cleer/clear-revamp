import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:cleer_admin/l10n/generated/app_localizations.dart';

/// Console text for the browser's language, available anywhere.
AppLocalizations get tr {
  final locale = PlatformDispatcher.instance.locale;
  return AppLocalizations.delegate.isSupported(locale) ? lookupAppLocalizations(locale) : lookupAppLocalizations(const Locale('en'));
}
