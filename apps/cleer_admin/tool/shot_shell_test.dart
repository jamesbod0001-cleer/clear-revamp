// Renders the side menu around a placeholder page. Same environment variables as tool/shot_harness.dart, plus
// SHOT_OPEN_MENU=1 to open the drawer on a phone before the picture.
import 'dart:io';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/shell.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/staff_mfa_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _fonts = '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts';
const _allPerms = 'customers.read,account.access,support.reply,account.actions,kyc.review,dispute.decide,refund.issue,payout.retry,risk.manage,delivery.manage,team.manage,role.change,data.export,pii.reveal,audit.read,access.request';

void main() {
  testWidgets('shell and side menu', (tester) async {
    for (final f in {'Roboto': ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'], 'MaterialIcons': ['MaterialIcons-Regular.otf']}.entries) {
      final loader = FontLoader(f.key);
      for (final file in f.value) {
        loader.addFont(Future.value(ByteData.view(File('$_fonts/$file').readAsBytesSync().buffer)));
      }
      await loader.load();
    }
    final env = Platform.environment;
    tester.view.physicalSize = Size(double.parse(env['SHOT_W'] ?? '1440'), double.parse(env['SHOT_H'] ?? '1200'));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionProvider.overrideWith((ref) async => StaffSession(id: 'staff', name: 'Ada Obi', email: 'staff@example.com',
            role: env['SHOT_ROLE'] ?? 'SUPERVISOR', permissions: (env['SHOT_PERMS'] ?? _allPerms).split(',').toSet())),
        staffMfaEnabledProvider.overrideWith((ref) async => true),
        staffDeviceRegistrationProvider('staff').overrideWith((ref) async {}),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, fontFamily: 'Roboto', visualDensity: VisualDensity.compact),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AdminShell(
          location: '/deliveries',
          child: PageScaffold(title: 'Deliveries', subtitle: 'The page you opened shows here.', child: Align(alignment: Alignment.topLeft, child: KitTile(title: 'Page content', child: Text('Placeholder')))),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    if (env['SHOT_OPEN_MENU'] == '1') {
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(env['SHOT_OUT'] ?? 'shot.png'));
  });
}
