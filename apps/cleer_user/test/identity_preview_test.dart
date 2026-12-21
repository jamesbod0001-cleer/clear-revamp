import 'dart:async';

import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/kyc/widgets/verify_identity_screen.dart';
import 'package:cleer_api/cleer_api.dart' show kycRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

/// P008 "Is this you?": after the number and before the selfie, the record behind it, masked. The full name only
/// comes after the face match.

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null, isRegistrationComplete: true);
}

class _Profile extends UserProfile {
  @override
  FutureOr<User?> build() => const User(
      id: 'u1', identityId: 'i1', phoneNumber: '+2348035551234', firstName: 'Tunde', lastName: 'Bakare', flutterwaveCustomerId: 'c1');
}

/// The server's previewIdentity, as a fake: answers [answer], or fails when it is null.
class _Kyc extends Fake implements KycRepository {
  _Kyc(this.answer);
  final IdentityPreview? answer;
  final asked = <(String, String)>[];
  @override
  Future<ResultDart<IdentityPreview, DataFailure>> previewIdentity({required String nin, String idType = 'NIN'}) async {
    asked.add((nin, idType));
    final a = answer;
    if (a == null) return const Failure(DataFailure.notFound());
    return Success(a);
  }
}

const _masked = IdentityPreview(found: true, maskedName: 'T**** A**** B****', ageBand: '30–39', state: 'Lagos', idLast3: '789');

List<Override> _app(_Kyc kyc) => [
      authUseCaseProvider.overrideWith(_SignedIn.new),
      userProfileProvider.overrideWith(_Profile.new),
      connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
      accountLimitProvider.overrideWith((ref) async => const AccountLimit(tier: KycTier.phone, limit: 0, used: 0, remaining: 0)),
      kycRepositoryProvider.overrideWithValue(kyc),
    ];

Future<void> _enterNumber(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('id-number')), '70123456789');
  await tester.tap(find.byKey(const Key('id-consent')));
  await settle(tester);
  await tester.tap(find.text('Continue'));
  await settle(tester);
}

void main() {
  test('the server’s answer reads as sent; a refusal is never shown', () {
    final p = IdentityPreview.fromJson(const {'found': true, 'maskedName': 'T**** B****', 'ageBand': '30–39', 'state': 'Lagos', 'idLast3': '789'});
    expect(p.showable, isTrue);
    expect(p.ageBand, '30–39');
    expect(IdentityPreview.fromJson(const {'found': false}).showable, isFalse);
  });

  testWidgets('after the number: "Is this you?" with the masked name, then the selfie', (tester) async {
    final kyc = _Kyc(_masked);
    await pumpScreen(tester, const VerifyIdentityScreen(), overrides: _app(kyc), size: const Size(390, 1400));
    await settle(tester);
    await _enterNumber(tester);

    expect(kyc.asked, [('70123456789', 'NIN')]);
    expect(find.byKey(const Key('id-preview')), findsOneWidget);
    expect(find.text('Is this you?'), findsOneWidget);
    expect(find.text('We found this record with your NIN.'), findsOneWidget);
    expect(find.text('LEGAL NAME'), findsOneWidget);
    expect(find.text('T**** A**** B****'), findsOneWidget);
    expect(find.text('Age 30–39 · Lagos · ••••••••789'), findsOneWidget);
    expect(find.text('This becomes your name on Cleer and can’t be edited. Your payout bank must be in this name.'), findsOneWidget);
    // Never the full name before the face match.
    expect(find.textContaining('BAKARE'), findsNothing);

    await tester.tap(find.text('Yes, that’s me · take a selfie'));
    await settle(tester);
    expect(find.byKey(const Key('id-preview')), findsNothing);
    expect(find.byKey(const Key('selfie-oval')), findsOneWidget);
  });

  testWidgets('"This isn’t me" goes back to the number, and the same number is not looked up twice', (tester) async {
    final kyc = _Kyc(_masked);
    await pumpScreen(tester, const VerifyIdentityScreen(), overrides: _app(kyc), size: const Size(390, 1400));
    await settle(tester);
    await _enterNumber(tester);
    expect(find.byKey(const Key('id-preview')), findsOneWidget);

    await tester.tap(find.text('This isn’t me'));
    await settle(tester);
    expect(find.byKey(const Key('id-preview')), findsNothing);
    expect(find.byKey(const Key('id-number')), findsOneWidget);
    expect(find.text('70123456789'), findsOneWidget, reason: 'kept to be corrected');

    await tester.tap(find.text('Continue'));
    await settle(tester);
    expect(find.byKey(const Key('id-preview')), findsOneWidget);
    expect(kyc.asked.length, 1, reason: 'each lookup is paid and capped');
  });

  testWidgets('no record, used up or unavailable: straight to the selfie, as before', (tester) async {
    for (final kyc in [_Kyc(const IdentityPreview(found: false)), _Kyc(null)]) {
      await pumpScreen(tester, const VerifyIdentityScreen(), overrides: _app(kyc), size: const Size(390, 1400));
      await settle(tester);
      await _enterNumber(tester);
      expect(find.byKey(const Key('id-preview')), findsNothing);
      expect(find.byKey(const Key('selfie-oval')), findsOneWidget);
    }
  });
}
