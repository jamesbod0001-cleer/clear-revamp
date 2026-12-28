// The parcel on the Delivery page opens once per delivery, and the phone remembers it after the app is closed.
import 'package:cleer/domain/providers/page_notes_store.dart';
import 'package:cleer/ui/core/art/art_pieces.dart';
import 'package:cleer/ui/delivery/widgets/delivery_scene.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

LocalFlags _flags(Map<String, String> store, {bool broken = false}) => LocalFlags(
      read: (key) async => broken ? throw StateError('no storage') : store[key],
      write: (key, value) async => broken ? throw StateError('no storage') : store[key] = value,
    );

Future<void> _loadArt(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() => precacheImage(const AssetImage(DeliveryArt.asset), tester.element(find.byType(SizedBox))));
}

Widget _scene({Set<String>? opened, ValueChanged<String>? onOpened, String id = 'p1'}) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 326,
            child: DeliveryScene(
              status: ShipmentStatus.confirmed,
              kind: DeliveryKind.rider,
              releaseHeld: false,
              shipmentId: id,
              opened: opened,
              onOpened: onOpened ?? (_) {},
            ),
          ),
        ),
      ),
    );

/// The Delivery page's wiring: the scene fed by the app's saved list, in a fresh app (a ProviderScope) each visit.
Widget _app(Map<String, String> store, List<String> opened) => ProviderScope(
      overrides: [localFlagsProvider.overrideWithValue(_flags(store))],
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 326,
              child: Consumer(
                builder: (context, ref, _) => DeliveryScene(
                  status: ShipmentStatus.confirmed,
                  kind: DeliveryKind.rider,
                  releaseHeld: false,
                  shipmentId: 'p1',
                  opened: ref.watch(openedParcelsProvider),
                  onOpened: (id) {
                    opened.add(id);
                    ref.read(openedParcelsProvider.notifier).mark(id);
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );

/// The first look (750 ms) is over; a parcel opening runs on until about 1.8 s.
Future<bool> _openingAt900ms(WidgetTester tester) async {
  for (var i = 0; i < 9; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return tester.hasRunningAnimations;
}

void main() {
  group('the saved list', () {
    test('starts unread, reads what was saved, and saves each new one', () async {
      final store = {'delivery_opened': 'a,b'};
      final c = ProviderContainer(overrides: [localFlagsProvider.overrideWithValue(_flags(store))]);
      addTearDown(c.dispose);
      expect(c.read(openedParcelsProvider), isNull, reason: 'not read yet');
      await Future<void>.delayed(Duration.zero);
      expect(c.read(openedParcelsProvider), {'a', 'b'});
      await c.read(openedParcelsProvider.notifier).mark('c');
      expect(store['delivery_opened'], 'a,b,c');
      await c.read(openedParcelsProvider.notifier).mark('c');
      expect(store['delivery_opened'], 'a,b,c', reason: 'once');
    });

    test('keeps the newest ${OpenedParcelsNotifier.keep}', () async {
      final store = <String, String>{};
      final c = ProviderContainer(overrides: [localFlagsProvider.overrideWithValue(_flags(store))]);
      addTearDown(c.dispose);
      c.read(openedParcelsProvider);
      await Future<void>.delayed(Duration.zero);
      for (var i = 0; i < OpenedParcelsNotifier.keep + 5; i++) {
        await c.read(openedParcelsProvider.notifier).mark('s$i');
      }
      final saved = store['delivery_opened']!.split(',');
      expect(saved.length, OpenedParcelsNotifier.keep);
      expect(saved.first, 's5');
      expect(saved.last, 's${OpenedParcelsNotifier.keep + 4}');
    });

    test('with no storage it still remembers for this visit', () async {
      final c = ProviderContainer(overrides: [localFlagsProvider.overrideWithValue(_flags({}, broken: true))]);
      addTearDown(c.dispose);
      c.read(openedParcelsProvider);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(openedParcelsProvider), isEmpty);
      await c.read(openedParcelsProvider.notifier).mark('p1');
      expect(c.read(openedParcelsProvider), {'p1'});
    });
  });

  group('the picture', () {
    testWidgets('the first time it is seen confirmed, the parcel opens and the app is told', (tester) async {
      await _loadArt(tester);
      final told = <String>[];
      await tester.pumpWidget(_scene(opened: const {}, onOpened: told.add));
      expect(await _openingAt900ms(tester), isTrue, reason: 'opening');
      expect(told, ['p1']);
    });

    testWidgets('a delivery already seen open is open at once, and nothing is told', (tester) async {
      await _loadArt(tester);
      final told = <String>[];
      await tester.pumpWidget(_scene(opened: const {'p1'}, onOpened: told.add));
      expect(await _openingAt900ms(tester), isFalse, reason: 'already open');
      expect(told, isEmpty);
    });

    testWidgets('while the saved list is still being read it waits, then opens only if it is new', (tester) async {
      await _loadArt(tester);
      final told = <String>[];
      await tester.pumpWidget(_scene(onOpened: told.add));
      expect(await _openingAt900ms(tester), isFalse, reason: 'waiting, not opening an old parcel again');
      expect(told, isEmpty);
      await tester.pumpWidget(_scene(opened: const {}, onOpened: told.add));
      expect(await _openingAt900ms(tester), isTrue);
      expect(told, ['p1']);
    });
  });

  testWidgets('remembered after the app is closed: the second visit finds the parcel already open', (tester) async {
    await _loadArt(tester);
    final store = <String, String>{};
    final opened = <String>[];
    await tester.pumpWidget(_app(store, opened));
    await tester.pump(const Duration(seconds: 3));
    expect(opened, ['p1'], reason: 'first visit: it opens');
    expect(store['delivery_opened'], 'p1');

    // The app is closed and opened again: a new ProviderScope, the same phone storage. (An app in a ProviderScope
    // always reports a running animation in tests, so the scene's own call says whether it opened.)
    opened.clear();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(store, opened));
    await tester.pump(const Duration(seconds: 3));
    expect(opened, isEmpty, reason: 'second visit: already open');
    expect(tester.takeException(), isNull);
  });
}
