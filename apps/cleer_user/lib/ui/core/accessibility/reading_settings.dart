import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Profile → Language: two reading aids kept on this phone.
/// [readAloud] reads a screen's key facts (amounts, deadlines, what to do next) when it opens, where the screen has them.
/// [bigText] makes text and buttons bigger across the whole app.
@immutable
class ReadingSettings {
  const ReadingSettings({this.readAloud = false, this.bigText = false});
  final bool readAloud;
  final bool bigText;
  ReadingSettings copyWith({bool? readAloud, bool? bigText}) => ReadingSettings(readAloud: readAloud ?? this.readAloud, bigText: bigText ?? this.bigText);
}

/// How much bigger text gets with "Bigger text and buttons". A phone already set larger keeps its own size.
const bigTextScale = 1.25;

/// The text size the app uses: the phone's own setting, raised to [bigTextScale] when bigger text is on.
TextScaler appTextScaler(TextScaler phone, ReadingSettings s) {
  if (!s.bigText) return phone;
  final current = phone.scale(100) / 100;
  return TextScaler.linear(math.max(current, bigTextScale));
}

/// Bigger buttons go with bigger text: Material controls get more room to tap.
ThemeData appThemeFor(ThemeData base, ReadingSettings s) =>
    s.bigText ? base.copyWith(visualDensity: const VisualDensity(horizontal: 1, vertical: 1), materialTapTargetSize: MaterialTapTargetSize.padded) : base;

ReadingSettings _saved = const ReadingSettings();
const _storage = FlutterSecureStorage();
const _readKey = 'read_aloud', _bigKey = 'big_text';

/// Before the first frame, so the first screen already has the saved text size.
Future<void> loadReadingSettings() async {
  try {
    _saved = ReadingSettings(readAloud: await _storage.read(key: _readKey) == 'on', bigText: await _storage.read(key: _bigKey) == 'on');
  } catch (e) {
    debugPrint('Saved reading settings unavailable: $e');
  }
}

class ReadingSettingsNotifier extends Notifier<ReadingSettings> {
  @override
  ReadingSettings build() => _saved;

  Future<void> save(ReadingSettings next) async {
    _saved = next;
    state = next;
    try {
      await _storage.write(key: _readKey, value: next.readAloud ? 'on' : 'off');
      await _storage.write(key: _bigKey, value: next.bigText ? 'on' : 'off');
    } catch (e) {
      debugPrint('Could not save reading settings: $e');
    }
  }
}

final readingSettingsProvider = NotifierProvider<ReadingSettingsNotifier, ReadingSettings>(ReadingSettingsNotifier.new);
