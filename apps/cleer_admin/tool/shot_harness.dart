// Renders one admin page to a PNG with sample data, for design review. Used by tool/shot_*_test.dart:
//   SHOT_OUT=/abs/path.png SHOT_W=1440 SHOT_H=1200 flutter test tool/shot_x_test.dart --update-goldens
// Optional: SHOT_ROLE (default SUPERVISOR), SHOT_PERMS (comma list), SHOT_TAP (text to tap before the picture).
import 'dart:io';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _fonts = '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts';
const _allPerms = 'customers.read,account.access,support.reply,account.actions,kyc.review,dispute.decide,refund.issue,payout.retry,risk.manage,delivery.manage,team.manage,role.change,data.export,pii.reveal,audit.read,access.request';

class _Api extends AdminApi {
  _Api(this.data);
  final dynamic Function(String view, Map<String, dynamic> params) data;
  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async {
    final d = data(view, params);
    if (d == null) throw StateError('No sample data for view "$view"');
    return d;
  }
}

/// Pumps [page] with [data] answering every admin view it loads, then saves the picture to SHOT_OUT.
Future<void> shoot(WidgetTester tester, Widget Function() page, dynamic Function(String view, Map<String, dynamic> params) data) async {
  for (final f in {'Roboto': ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'], 'MaterialIcons': ['MaterialIcons-Regular.otf']}.entries) {
    final loader = FontLoader(f.key);
    for (final file in f.value) {
      loader.addFont(Future.value(ByteData.view(File('$_fonts/$file').readAsBytesSync().buffer)));
    }
    await loader.load();
  }
  final env = Platform.environment;
  tester.view.physicalSize = Size(double.parse(env['SHOT_W'] ?? '1440'), double.parse(env['SHOT_H'] ?? '1400'));
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      adminApiProvider.overrideWithValue(_Api(data)),
      sessionProvider.overrideWith((ref) async => StaffSession(id: 'staff', name: 'Ada Obi', email: 'staff@example.com',
          role: env['SHOT_ROLE'] ?? 'SUPERVISOR', permissions: (env['SHOT_PERMS'] ?? _allPerms).split(',').toSet())),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      // Same theme as lib/main.dart.
      theme: ThemeData(
        useMaterial3: true, fontFamily: 'Roboto',
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.secondary, primary: AppColors.secondary, secondary: AppColors.primary, surface: Colors.white),
        scaffoldBackgroundColor: AppColors.surfaceMuted,
        cardTheme: CardThemeData(elevation: 0, color: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border))),
        dividerColor: AppColors.surfaceSoft,
        visualDensity: VisualDensity.compact,
      ),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: page()),
    ),
  ));
  await tester.pumpAndSettle();
  final tap = env['SHOT_TAP'];
  if (tap != null && tap.isNotEmpty) {
    await tester.tap(find.text(tap).first);
    await tester.pumpAndSettle();
  }
  await expectLater(find.byType(MaterialApp), matchesGoldenFile(env['SHOT_OUT'] ?? 'shot.png'));
}
