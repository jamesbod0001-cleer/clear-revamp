import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations_en.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture, debugPrint;
import 'package:flutter/widgets.dart' show LocalizationsDelegate;

// English ships with the app. The other languages are separate files, fetched the first time one is used.
final AppLocalizations _english = AppLocalizationsEn();
final _loaded = <String, AppLocalizations>{'en': _english};

/// App text for the chosen language, available anywhere, including helpers with no BuildContext.
/// English until the chosen language has been fetched (see [loadTr]).
AppLocalizations get tr => _loaded[(appLocaleOverride ?? PlatformDispatcher.instance.locale).languageCode] ?? _english;

/// Fetches a language so `tr` can use it. English if the language isn't offered or can't be fetched.
Future<AppLocalizations> loadTr(Locale locale) {
  final ready = _loaded[locale.languageCode];
  if (ready != null) return SynchronousFuture(ready);
  if (!AppLocalizations.delegate.isSupported(locale)) return SynchronousFuture(_english);
  return lookupAppLocalizations(locale).then((l) => _loaded[locale.languageCode] = l).catchError((Object e) {
    debugPrint('Language ${locale.languageCode} unavailable: $e');
    return _english;
  });
}

/// The app's text delegate: the generated one, plus keeping `tr` in step with what has been fetched.
class TrDelegate extends LocalizationsDelegate<AppLocalizations> {
  const TrDelegate();
  @override
  bool isSupported(Locale locale) => AppLocalizations.delegate.isSupported(locale);
  @override
  Future<AppLocalizations> load(Locale locale) => loadTr(locale);
  @override
  bool shouldReload(TrDelegate old) => false;
}
