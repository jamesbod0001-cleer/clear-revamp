import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Languages offered in the app, with their own names. Pidgin, Yoruba, Hausa and Igbo are partial drafts.
const appLanguages = <(String code, String name)>[
  ('en', 'English'),
  ('pcm', 'Naijá (Pidgin)'),
  ('yo', 'Yorùbá'),
  ('ha', 'Hausa'),
  ('ig', 'Igbo'),
];

/// The language chosen in the app, or null to follow the phone. Read by `tr` and by the app's locale.
Locale? appLocaleOverride;

const _storage = FlutterSecureStorage();
const _key = 'app_language';

/// Before the first frame, so `tr` and the first screen use the saved language.
Future<void> loadSavedLanguage() async {
  try {
    final code = await _storage.read(key: _key);
    if (code != null && appLanguages.any((l) => l.$1 == code)) appLocaleOverride = Locale(code);
  } catch (e) {
    debugPrint('Saved language unavailable: $e');
  }
}

class AppLanguage extends Notifier<Locale?> {
  @override
  Locale? build() => appLocaleOverride;

  Future<void> choose(String? code) async {
    appLocaleOverride = code == null ? null : Locale(code);
    state = appLocaleOverride;
    try {
      code == null ? await _storage.delete(key: _key) : await _storage.write(key: _key, value: code);
    } catch (e) {
      debugPrint('Could not save language: $e');
    }
  }
}

final appLanguageProvider = NotifierProvider<AppLanguage, Locale?>(AppLanguage.new);

/// Wraps a delegate so a language it doesn't cover (Pidgin, Hausa…) gets its English version instead of nothing.
class FallbackLocalizationsDelegate<T> extends LocalizationsDelegate<T> {
  const FallbackLocalizationsDelegate(this.inner);
  final LocalizationsDelegate<T> inner;
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<T> load(Locale locale) => inner.load(inner.isSupported(locale) ? locale : const Locale('en'));
  @override
  bool shouldReload(covariant LocalizationsDelegate<T> old) => false;
  // Not `T`: inside the app's delegate list `T` is inferred as dynamic, and every wrapped delegate after the
  // first would then be dropped as a duplicate, leaving its translations missing.
  @override
  Type get type => inner.type;
}
