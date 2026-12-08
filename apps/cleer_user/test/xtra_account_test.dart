import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/ui/core/accessibility/reading_settings.dart';
import 'package:cleer/ui/core/widgets/offline_money.dart';
import 'package:cleer/ui/profile/language_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'screenshots/harness.dart';

void main() {
  test('bigger text raises the phone’s size to the app’s, never lowers it', () {
    expect(appTextScaler(TextScaler.noScaling, const ReadingSettings()).scale(10), 10);
    expect(appTextScaler(TextScaler.noScaling, const ReadingSettings(bigText: true)).scale(10), 10 * bigTextScale);
    expect(appTextScaler(const TextScaler.linear(1.6), const ReadingSettings(bigText: true)).scale(10), 16);
  });

  testWidgets('Language: read aloud and bigger text are saved only on Save', (tester) async {
    late WidgetRef captured;
    await pumpScreen(tester, Consumer(builder: (context, ref, _) {
      captured = ref;
      return const LanguageSettingsScreen();
    }), size: const Size(390, 1200));
    expect(find.text('Read important screens aloud'), findsOneWidget);
    expect(find.text('Bigger text and buttons'), findsOneWidget);
    expect(find.byKey(const Key('lang-pcm')), findsOneWidget);
    await tester.tap(find.descendant(of: find.byKey(const Key('read-aloud')), matching: find.byType(Switch)));
    await tester.tap(find.descendant(of: find.byKey(const Key('big-text')), matching: find.byType(Switch)));
    await tester.pump();
    expect(captured.read(readingSettingsProvider).bigText, isFalse, reason: 'nothing changes before Save');
    await tester.tap(find.byKey(const Key('lang-save')));
    await tester.pumpAndSettle();
    expect(captured.read(readingSettingsProvider).readAloud, isTrue);
    expect(captured.read(readingSettingsProvider).bigText, isTrue);
  });

  testWidgets('offline: money buttons say why they stop, and stop', (tester) async {
    var blocked = false;
    await pumpScreen(
      tester,
      Scaffold(body: Consumer(builder: (context, ref, _) => Column(children: [
            const OfflineMoneyNotice(OfflineMoney.release),
            const OfflineMoneyNotice(OfflineMoney.accept),
            const OfflineMoneyNotice(OfflineMoney.pay),
            TextButton(key: const Key('try-release'), onPressed: () => blocked = blockedOffline(context, ref, OfflineMoney.release), child: const Text('go')),
          ]))),
      overrides: [isOfflineProvider.overrideWithValue(true)],
    );
    expect(find.byKey(const ValueKey('offline-money-release')), findsOneWidget);
    expect(find.text('You can’t accept a deal while offline. Nothing has changed. Reconnect to continue.'), findsOneWidget);
    expect(find.byKey(const ValueKey('offline-money-pay')), findsOneWidget);
    await tester.tap(find.byKey(const Key('try-release')));
    await tester.pump();
    expect(blocked, isTrue);
  });

  testWidgets('online: no notice and nothing is blocked', (tester) async {
    await pumpScreen(tester, const Scaffold(body: OfflineMoneyNotice(OfflineMoney.release)), overrides: [isOfflineProvider.overrideWithValue(false)]);
    expect(find.byKey(const ValueKey('offline-money-release')), findsNothing);
  });
}
