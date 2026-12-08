import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/security/check_seller/check_seller_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

class _SignedOut extends AuthUseCase {
  @override
  AuthState build() => const AuthState.signedOut();
}

class _Repo extends Fake implements GrowthRepository {
  _Repo(this.answer);
  final Map<String, dynamic> answer;
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return Success(answer);
  }

  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return Success(answer);
  }
}

Future<void> _check(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('check-seller-input')), text);
  await tester.tap(find.byKey(const Key('check-seller-run')));
  await tester.pumpAndSettle();
}

void main() {
  test('only links to other sites are flagged before a lookup', () {
    expect(outsideLinkHost('https://cleer-payments.com.ng/s/bimbo'), 'cleer-payments.com.ng');
    expect(outsideLinkHost('bimbo-bakes.shop/pay'), 'bimbo-bakes.shop');
    expect(outsideLinkHost('https://cleerpayments.com/s/bimbos-bakes'), isNull);
    expect(outsideLinkHost('cleerpayments.com/s/bimbos-bakes'), isNull);
    expect(outsideLinkHost('@bimbos-bakes'), isNull);
    expect(outsideLinkHost('0803 123 4567'), isNull);
  });

  testWidgets('the preview shop link is a real Cleer seller, and paying opens their shop', (tester) async {
    await pumpScreen(
      tester,
      const CheckSellerScreen(),
      size: const Size(390, 1300),
      overrides: [guestModeProvider.overrideWith(_GuestOn.new), authUseCaseProvider.overrideWith(_SignedOut.new)],
      extraRoutes: [GoRoute(path: '/s/:handle', builder: (_, s) => Text('shop ${s.pathParameters['handle']}'))],
    );
    expect(find.text(tr.buy2BadgeTitle), findsOneWidget);
    expect(find.text(tr.buy2Check1Sub(AppConfig.publicHost)), findsOneWidget);
    expect(find.text(tr.buy2CheckSellerRun), findsOneWidget);
    await tester.tap(find.byKey(const Key('check-seller-try')));
    await tester.tap(find.byKey(const Key('check-seller-run')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('check-seller-real')), findsOneWidget);
    expect(find.text('Bimbo’s Bakes · ${tr.xtraTrustPill('88', tr.xtraBandExcellent)} · ${tr.buy2CheckIdBusiness}.'), findsOneWidget);
    await tester.tap(find.text(tr.buy2PaySellerSafely));
    await tester.pumpAndSettle();
    expect(find.text('shop bimbos-bakes'), findsOneWidget);
  });

  testWidgets('a look-alike link is warned about and never looked up', (tester) async {
    final repo = _Repo(const {});
    await pumpScreen(tester, const CheckSellerScreen(), size: const Size(390, 1300),
        overrides: [growthRepositoryProvider.overrideWithValue(repo), authUseCaseProvider.overrideWith(_SignedOut.new)]);
    await _check(tester, 'https://cleer-payments.com.ng/s/bimbos-bakes');
    expect(find.byKey(const Key('check-seller-outside')), findsOneWidget);
    expect(find.text(tr.buy2CheckNotCleerBody('cleer-payments.com.ng', AppConfig.publicHost)), findsOneWidget);
    expect(repo.calls, isEmpty);
    expect(find.text(tr.buy2PaySellerSafely), findsNothing);
  });

  testWidgets('a reported shop is not offered for payment; an unknown one asks for the real link', (tester) async {
    final bad = _Repo(const {'kind': 'bad', 'title': '4 scam reports', 'body': 'Do not pay.', 'rows': [], 'subject': 'HANDLE',
      'seller': {'handle': 'x-shop', 'name': 'X Shop', 'trust': 40, 'verified': false, 'business': false}});
    await pumpScreen(tester, const CheckSellerScreen(), size: const Size(390, 1300),
        overrides: [growthRepositoryProvider.overrideWithValue(bad), authUseCaseProvider.overrideWith(_SignedOut.new)]);
    await _check(tester, '@x-shop');
    expect(bad.calls.single.$1, 'scamCheck');
    expect(find.byKey(const Key('check-seller-bad')), findsOneWidget);
    expect(find.text(tr.buy2PaySellerSafely), findsNothing);
  });

  testWidgets('no shop found', (tester) async {
    final none = _Repo(const {'kind': 'fresh', 'title': 'Not on Cleer · no history', 'body': 'We have no record of this.', 'rows': [], 'subject': 'PHONE', 'seller': null});
    await pumpScreen(tester, const CheckSellerScreen(), size: const Size(390, 1300),
        overrides: [growthRepositoryProvider.overrideWithValue(none), authUseCaseProvider.overrideWith(_SignedOut.new)]);
    await _check(tester, '0803 000 0000');
    expect(find.byKey(const Key('check-seller-none')), findsOneWidget);
    expect(find.text(tr.buy2CheckNoShop), findsOneWidget);
  });
}
