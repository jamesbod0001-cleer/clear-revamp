// Renders a screen with fake providers and writes a PNG, so every screen can be
// compared with the prototype without a backend. Run with:
//   SHOTS=/path/to/dir flutter test test/screenshots
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:cleer/ui/core/art/art_sheet.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';

final _rootKey = GlobalKey();
bool _fontsLoaded = false;

/// Loads every font in FontManifest.json so text and icons render for real.
Future<void> loadAppFonts() async {
  if (_fontsLoaded) return;
  final manifest = json.decode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest) {
    final loader = FontLoader(family['family'] as String);
    for (final font in family['fonts'] as List) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
  _fontsLoaded = true;
}

Future<void> pumpScreen(
  WidgetTester tester,
  Widget screen, {
  List<Override> overrides = const [],
  Size size = const Size(390, 844),
  List<GoRoute> extraRoutes = const [],
  bool settled = true,
}) async {
  await tester.runAsync(loadAppFonts);
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, __) => screen), ...extraRoutes]);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: RepaintBoundary(
        key: _rootKey,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          localizationsDelegates: [...AppLocalizations.localizationsDelegates, ...UiLocalizations.localizationsDelegates],
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    ),
  );
  // A test that films an entrance animation from its first frame passes settled: false.
  if (settled) await settle(tester);
}

/// Pumps a few frames and decodes any images; pumpAndSettle hangs on screens with timers.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      try {
        await precacheImage((e.widget as Image).image, e);
      } catch (_) {}
    }
  });
  await tester.pump(const Duration(milliseconds: 150));
}

/// Decodes the picture sheets of the drawings on screen (ArtSheet), then lets their entrance play out, so a shot shows
/// the finished picture rather than an empty or half-drawn one.
Future<void> settleArt(WidgetTester tester, {int ms = 2600}) async {
  await tester.runAsync(() async {
    for (final e in find.byType(ArtSheet).evaluate()) {
      await precacheImage(AssetImage((e.widget as ArtSheet).asset), e);
    }
  });
  for (var t = 0; t < ms; t += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> snap(WidgetTester tester, String name) async {
  final dir = Platform.environment['SHOTS'] ?? 'build/shots';
  Directory(dir).createSync(recursive: true);
  final boundary = tester.renderObject(find.byKey(_rootKey)) as RenderRepaintBoundary;
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2));
  final bytes = await tester.runAsync(() => image!.toByteData(format: ui.ImageByteFormat.png));
  File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

/// Business tools shows three tools and More tools (prototype v2). Opens the rest, when there are more.
Future<void> openAllTools(WidgetTester tester) async {
  final more = find.byKey(const ValueKey('tools-more'));
  if (more.evaluate().isEmpty) return;
  await tester.ensureVisible(more);
  await tester.pump();
  await tester.tap(more);
  await tester.pump();
}

/// Profile's groups are folded (prototype v2). Opens every one.
Future<void> openProfileGroups(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    final g = find.byKey(ValueKey('profile-group-$i'));
    if (g.evaluate().isEmpty) break;
    final head = find.descendant(of: g, matching: find.byType(InkWell)).first;
    await tester.ensureVisible(head);
    await tester.pump();
    await tester.tap(head);
    await tester.pump();
  }
}
