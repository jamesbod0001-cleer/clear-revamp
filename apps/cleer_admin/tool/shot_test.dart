// Renders the customer page to a PNG with sample data, for design review:
//   SHOT_OUT=/abs/path.png flutter test tool/shot_test.dart
import 'dart:io';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/pages/customers_page.dart';
import 'package:cleer_admin/ui/pages/overview_page.dart';

import 'dart:math' as math;
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _fonts = '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts';

class _Api extends AdminApi {
  @override
  Stream<Map<String, dynamic>> watchChanges() => const Stream.empty();
  @override
  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async {
    if (view == 'overview') {
      final r = math.Random(7);
      final n = params['days'] == 0 ? 90 : params['days'] as int;
      final daily = [
        for (var i = 0; i < n; i++)
          () {
            final c = 3 + r.nextInt(9) + i ~/ 12;
            final v = c * (18000 + r.nextInt(42000));
            return {'day': DateTime(2026, 11, 30).subtract(Duration(days: n - 1 - i)).toIso8601String().substring(0, 10),
              'value': v, 'count': c, 'paid': (v * .8).round(), 'revenue': (v * .015).round(), 'users': 1 + r.nextInt(6)};
          }(),
      ];
      return {
        'asOf': '2026-11-30T16:00:00Z', 'inEscrow': 4830000, 'openDisputes': 3, 'kycQueue': 7, 'openExceptions': 0, 'highExceptions': 0,
        'counts': {
          'FUNDED': {'n': 14, 'value': 1250000}, 'IN_PROGRESS': {'n': 31, 'value': 2410000}, 'READY_FOR_RELEASE': {'n': 9, 'value': 640000},
          'PROCESSING_RELEASE': {'n': 2, 'value': 180000}, 'DISPUTED': {'n': 3, 'value': 350000}, 'RELEASED': {'n': 412, 'value': 31800000},
        },
        'analytics': {
          'days': params['days'], 'agreementCount': 1284, 'agreementValue': 48250000, 'paidVolume': 39120000, 'paymentCount': 1012,
          'cleerRevenue': 586800, 'newUsers': 2140, 'daily': daily,
          'funnel': [
            {'stage': 'created', 'count': 1284}, {'stage': 'accepted', 'count': 1090}, {'stage': 'funded', 'count': 1012},
            {'stage': 'ready', 'count': 884}, {'stage': 'released', 'count': 861},
          ],
          'categories': {
            'ELECTRONICS': {'count': 402, 'value': 21400000}, 'FASHION': {'count': 388, 'value': 9800000}, 'SERVICES': {'count': 190, 'value': 8100000},
            'VEHICLES': {'count': 24, 'value': 6200000}, 'HOME_GOODS': {'count': 280, 'value': 2750000},
          },
          'paymentMethods': {
            'BANK_TRANSFER': {'count': 610, 'value': 24900000}, 'CARD': {'count': 330, 'value': 11200000}, 'USSD': {'count': 72, 'value': 3020000},
          },
        },
      };
    }
    if (view == 'customerSupport') {
      return {
        'userId': 'u', 'snapshotAt': '2026-11-30T16:00:00Z',
        'access': {
          'status': 'CONFIRMED', 'enabled': true, 'accountStatus': 'ACTIVE', 'phoneVerified': false, 'emailVerified': true,
          'mfa': ['AUTHENTICATOR'], 'canSendReset': true, 'lastChangedAt': '2026-11-29T10:00:00Z', 'createdAt': '2026-11-14T18:10:00Z',
          'problems': [
            {'code': 'MFA_ON', 'text': 'Two-step sign-in is on (authenticator app). If they lost that phone or app, clear it.', 'fix': 'access.clearMfa'},
          ],
        },
        'identity': {
          'tier': 'PHONE', 'verified': false, 'locked': true, 'attemptsLeft': 0, 'decision': 'LOCKED',
          'summary': 'Locked after 5 failed attempts in 7 days. They cannot try again until someone unlocks it.',
          'lockedAt': '2026-11-29T22:12:54Z', 'unlockedAt': null, 'inReviewId': null, 'holdsIdClaim': false,
          'attempts': [
            {'id': 'a1', 'idType': 'NIN', 'status': 'FAILED', 'reason': 'REJECTED_BY_REVIEW', 'reasonText': 'A reviewer rejected the check.', 'reviewNote': 'Name does not match', 'createdAt': '2026-11-29T21:57:15Z'},
            for (var i = 0; i < 4; i++)
              {'id': 'l$i', 'idType': 'NIN', 'status': 'FAILED', 'reason': 'LIVENESS_FAILED', 'reasonText': 'The selfie failed the liveness check (photo of a photo or screen, or poor light).', 'reviewNote': null, 'createdAt': '2026-11-2${5 + (i ~/ 3)}T19:2$i:00Z'},
          ],
        },
        'deliveries': [
          {'id': 's1', 'agreementId': 'g1', 'shortCode': 'CL-4821', 'role': 'BUYER', 'status': 'ISSUE', 'statusText': 'Problem reported', 'method': 'RIDER', 'provider': null, 'riderName': 'Musa A.', 'waybillNumber': null,
           'lastEvent': {'type': 'ISSUE', 'note': 'Rider could not reach the seller', 'at': '2026-11-30T10:00:00Z'}, 'issue': {'type': 'ISSUE', 'note': 'Rider could not reach the seller', 'at': '2026-11-30T10:00:00Z'}, 'needsAttention': true, 'stale': false, 'createdAt': '2026-11-30T09:00:00Z'},
          {'id': 's2', 'agreementId': 'g2', 'shortCode': 'CL-4410', 'role': 'SELLER', 'status': 'IN_TRANSIT', 'statusText': 'On the way', 'method': 'COURIER', 'provider': 'shipbubble', 'riderName': null, 'waybillNumber': 'SB-99812',
           'lastEvent': {'type': 'PICKED_UP', 'note': null, 'at': '2026-11-27T08:00:00Z'}, 'issue': null, 'needsAttention': true, 'stale': true, 'createdAt': '2026-11-26T09:00:00Z'},
          {'id': 's3', 'agreementId': 'g3', 'shortCode': 'CL-3907', 'role': 'BUYER', 'status': 'CONFIRMED', 'statusText': 'Delivered and confirmed', 'method': 'RIDER', 'provider': null, 'riderName': 'Tunde', 'waybillNumber': null,
           'lastEvent': {'type': 'BUYER_CONFIRMED', 'note': null, 'at': '2026-11-20T15:00:00Z'}, 'issue': null, 'needsAttention': false, 'stale': false, 'createdAt': '2026-11-19T09:00:00Z'},
        ],
      };
    }
    row(String id, String status, [Map<String, dynamic> extra = const {}]) => {'id': id, 'status': status, 'createdAt': '2026-11-2${id.hashCode % 9}T12:00:00Z', ...extra};
    return {
      'customer': {
        'id': 'u', 'displayName': 'O. A.', 'email': '[email hidden]', 'phoneNumber': '••••3605', 'stage': 'PROFILE_CREATED', 'profileExists': true,
        'createdAt': '2026-11-14T18:10:00Z', 'verification': {'email': true, 'sms': false}, 'kycTier': 'PHONE', 'accountStatus': 'ACTIVE',
      },
      'agreements': [row('g1', 'FUNDED', {'shortCode': 'CL-4821', 'amount': 45000, 'role': 'BUYER'}), row('g2', 'IN_PROGRESS', {'shortCode': 'CL-4410', 'amount': 120000, 'role': 'SELLER'}), row('g3', 'RELEASED', {'shortCode': 'CL-3907', 'amount': 18000, 'role': 'BUYER'})],
      'verification': [for (var i = 0; i < 5; i++) row('v$i', 'FAILED', {'kind': 'IDENTITY'})],
      'payments': [row('p1', 'SUCCESS', {'agreementId': 'g1', 'amount': 45000}), row('p2', 'SUCCESS', {'agreementId': 'g3', 'amount': 18000})],
      'deliveries': [row('s1', 'ISSUE', {'agreementId': 'g1'}), row('s2', 'IN_TRANSIT', {'agreementId': 'g2'}), row('s3', 'CONFIRMED', {'agreementId': 'g3'})],
      'disputes': [row('d1', 'AWAITING_RESPONSE', {'agreementId': 'g1'})],
      'payouts': [row('o1', 'PAID', {'agreementId': 'g3', 'amount': 17500})],
      'refunds': <Map>[],
      'referrals': <Map>[],
      'support': [row('t1', 'WAITING_HUMAN', {'subject': 'Rider did not arrive'})],
      'timeline': [
        {'id': 'h1', 'kind': 'AGREEMENT', 'entityId': 'g1', 'title': 'AWAITING_FUNDS → FUNDED', 'createdAt': '2026-11-30T08:00:00Z'},
        {'id': 'registration', 'kind': 'REGISTRATION', 'entityId': 'u', 'title': 'Account registered', 'createdAt': '2026-11-14T18:10:00Z'},
      ],
      'volume': {'lifetimeVolume': 183000, 'reservedVolume': 45000},
    };
  }
}

void main() {
  testWidgets('customer page screenshot', (tester) async {
    for (final f in {'Roboto': ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'], 'MaterialIcons': ['MaterialIcons-Regular.otf']}.entries) {
      final loader = FontLoader(f.key);
      for (final file in f.value) {
        loader.addFont(Future.value(ByteData.view(File('$_fonts/$file').readAsBytesSync().buffer)));
      }
      await loader.load();
    }
    final size = Size(double.parse(Platform.environment['SHOT_W'] ?? '1280'), double.parse(Platform.environment['SHOT_H'] ?? '2600'));
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    final perms = (Platform.environment['SHOT_PERMS'] ?? 'customers.read,support.reply,account.access,account.actions,kyc.review,delivery.manage,pii.reveal').split(',').toSet();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        adminApiProvider.overrideWithValue(_Api()),
        sessionProvider.overrideWith((ref) async => StaffSession(id: 'staff', name: 'Staff', email: 'staff@example.com', role: Platform.environment['SHOT_ROLE'] ?? 'SUPERVISOR', permissions: perms)),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true, fontFamily: 'Roboto',
          colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary, primary: AppColors.primary, surface: Colors.white),
          scaffoldBackgroundColor: AppColors.surfaceMuted,
          cardTheme: CardThemeData(elevation: 0, color: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border))),
          visualDensity: VisualDensity.compact,
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: switch (Platform.environment['SHOT_PAGE']) {
          'overview' => const OverviewPage(),
          _ => const CustomerJourneyPage(id: 'u'),
        }),
      ),
    ));
    await tester.pumpAndSettle();
    final tab = Platform.environment['SHOT_TAB'];
    if (tab != null && tab.isNotEmpty) {
      await tester.tap(find.text(tab).first);
      await tester.pumpAndSettle();
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(Platform.environment['SHOT_OUT'] ?? 'shot.png'));
  });
}
