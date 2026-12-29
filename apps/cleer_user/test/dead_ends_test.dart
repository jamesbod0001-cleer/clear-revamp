import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
// Pages and buttons that used to lead nowhere: the payment link page opened by its address, the Business tools
// hints, and Close account from Data & privacy.
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/business/widgets/business_tools_screen.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/ui/payment_links/widgets/payment_link_detail_screen.dart';
import 'package:cleer/ui/profile/close_account/exit_survey_sheet.dart';
import 'package:cleer/ui/profile/profile/widgets/profile_screen.dart';
import 'package:cleer_api/cleer_api.dart' show kycRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Links extends UserPaymentLinks {
  _Links(this.load);
  final Future<List<PaymentLink>> Function() load;
  @override
  Future<List<PaymentLink>> build() => load();
}

class _Kyc implements KycRepository {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> accountAction(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    // The server's answer to a password that isn't the account's (account-action `close`).
    if (action == 'close') return const Failure(DataFailure.unknown(code: 'WRONG_PASSWORD', message: 'That password isn’t right. Check it and try again.'));
    return const Success({'ok': true});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _link = PaymentLink(id: 'l1', title: 'Ankara set', slug: 'ankara', handle: 'ada', amount: 15000);

void main() {
  group('payment link page opened by its address', () {
    Future<void> open(WidgetTester tester, Future<List<PaymentLink>> Function() load, {String id = 'l1'}) => pumpScreen(
          tester,
          PaymentLinkDetailLoader(linkId: id),
          size: const Size(390, 1800),
          overrides: [userPaymentLinksProvider.overrideWith(() => _Links(load))],
          extraRoutes: [GoRoute(path: PaymentLinksRoute().location, builder: (_, _) => const Scaffold(body: Text('Links list')))],
        );

    testWidgets('a link that is not in this account says so and leads back to the list', (tester) async {
      await open(tester, () async => [_link], id: 'someone-elses');
      await settle(tester);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(tr.paymentLinkNotFoundTitle), findsOneWidget);
      await tester.tap(find.text(tr.backToPaymentLinks));
      await settle(tester);
      expect(find.text('Links list'), findsOneWidget);
    });

    testWidgets('a failed request offers a retry instead of spinning for ever', (tester) async {
      await open(tester, () async => throw Exception('offline'));
      await settle(tester);
      expect(find.byType(RequestFailureView), findsOneWidget);
      expect(find.text(tr.tryAgain), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a link in the list opens', (tester) async {
      await open(tester, () async => [_link]);
      await settle(tester);
      expect(find.byType(PaymentLinkDetailScreen), findsOneWidget);
    });
  });

  testWidgets('a Business tools hint is in the app language and opens the page it points to', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => openBusinessTool(context, 'stock'), child: const Text('open')))),
      // A seller with a storefront: the tool lives there, so the hint names its real button.
      overrides: [myStorefrontProvider.overrideWith((ref) async => const Storefront(id: 's', ownerId: 'u', handle: 'ada', name: 'Ada', status: 'LIVE'))],
      extraRoutes: [GoRoute(path: StorefrontRoute().location, builder: (_, _) => const Scaffold(body: Text('Shop')))],
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.text('Shop'), findsOneWidget);
    expect(find.text(tr.bizHintStockListing), findsOneWidget);
  });

  testWidgets('Close account opens the exit survey, and choosing support is recorded', (tester) async {
    final kyc = _Kyc();
    await pumpScreen(
      tester,
      Scaffold(body: Consumer(builder: (context, ref, _) => TextButton(onPressed: () => showCloseAccountSheet(context, ref), child: const Text('open')))),
      size: const Size(390, 1000),
      overrides: [kycRepositoryProvider.overrideWithValue(kyc)],
      extraRoutes: [GoRoute(path: HelpSupportRoute().location, builder: (_, _) => const Scaffold(body: Text('Support chat')))],
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.byType(ExitSurveySheet), findsOneWidget);
    await tester.tap(find.text(tr.somethingElse));
    await settle(tester);
    await tester.tap(find.text(tr.openChat));
    await settle(tester);
    expect(kyc.calls.single.$1, 'contactSupport');
    expect(kyc.calls.single.$2, {'reason': 'OTHER'});
    expect(find.text('Support chat'), findsOneWidget);
  });

  testWidgets('Close account sends the password, and a wrong one is said plainly', (tester) async {
    final kyc = _Kyc();
    await pumpScreen(
      tester,
      Scaffold(body: Consumer(builder: (context, ref, _) => TextButton(onPressed: () => showCloseAccountSheet(context, ref), child: const Text('open')))),
      size: const Size(390, 1000),
      overrides: [kycRepositoryProvider.overrideWithValue(kyc)],
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.text(tr.feesAreTooHigh));
    await settle(tester);
    await tester.tap(find.text(tr.closeMyAccountAnyway));
    await settle(tester);
    await tester.tap(find.text(tr.closeAccountConfirmAction));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('close-account-password-field')), 'not-it');
    await settle(tester);
    await tester.tap(find.byKey(const Key('close-account-password-confirm')));
    await settle(tester);
    expect(kyc.calls.single.$1, 'close');
    expect(kyc.calls.single.$2, {'reason': 'FEES', 'password': 'not-it'});
    expect(find.text(tr.closeAccountWrongPassword), findsOneWidget);
    expect(find.byKey(const Key('close-account-password')), findsOneWidget);
  });
}
