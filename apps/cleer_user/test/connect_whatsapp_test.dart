import 'dart:async';

import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/whatsapp/connect_whatsapp_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Profile extends UserProfile {
  @override
  User? build() => null;
}

class _Named extends UserProfile {
  @override
  User? build() => const User(id: 'u1', identityId: 'i1', phoneNumber: '+2348031234567', firstName: 'Tunde', lastName: 'Adeyemi', flutterwaveCustomerId: 'f1');
}

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null);
}

class _SignedOut extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
}

class _WhatsApp extends Fake implements GrowthRepository {
  _WhatsApp({this.expired = false, this.status = const {'linked': false}, this.otherNumber = false});
  final bool expired;
  final Map<String, dynamic> status;
  /// The link was sent to a number that isn't the account's verified phone (a forwarded link, or a second line).
  final bool otherNumber;
  final calls = <String, Map<String, dynamic>>{};

  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls[action] = payload;
    switch (action) {
      case 'whatsAppLinkPreview':
        if (expired) return const Failure(DataFailure.unknown(code: 'NOT_AVAILABLE', message: 'This link is no longer available.'));
        if (otherNumber) return const Success({'maskedNumber': '+234 80•• ••• 4567', 'matchesVerifiedPhone': false, 'confirmNumberNeeded': true, 'alreadyLinkedToYou': false});
        return const Success({'maskedNumber': '+234 80•• ••• 4567', 'matchesVerifiedPhone': true, 'confirmNumberNeeded': false, 'alreadyLinkedToYou': false});
      case 'whatsAppStatus':
        return Success(status);
      case 'linkWhatsApp':
        if (otherNumber && payload['confirmNumber'] != '08012344567') {
          return const Failure(DataFailure.unknown(code: 'NUMBER_MISMATCH', message: 'That isn’t the number this link was sent to, so nothing was connected.'));
        }
        return const Success({'linked': true, 'maskedNumber': '+234 80•• ••• 4567'});
      default:
        throw StateError('Unexpected action $action');
    }
  }
}

void main() {
  testWidgets('a signed-in customer connects the WhatsApp number from the link', (tester) async {
    final repo = _WhatsApp();
    await pumpScreen(tester, const ConnectWhatsAppScreen(token: 'tok123'), overrides: [
      userProfileProvider.overrideWith(_Profile.new),
      authUseCaseProvider.overrideWith(_SignedIn.new),
      growthRepositoryProvider.overrideWithValue(repo),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Connect WhatsApp +234 80•• ••• 4567 to your Cleer account?'), findsOneWidget);
    expect(find.text('This is your verified number.'), findsOneWidget);
    expect(find.text('Not me'), findsOneWidget);
    expect(find.byKey(const ValueKey('whatsapp-hero')), findsNothing, reason: 'WA-Connect has no banner');
    expect(find.text('You can check deals, start deals and get updates on WhatsApp. Paying and releasing money always opens Cleer.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('whatsapp-connect')));
    await tester.pumpAndSettle();
    expect(repo.calls['linkWhatsApp'], {'token': 'tok123'});
    expect(find.text('Connected. Go back to WhatsApp to continue.'), findsOneWidget);
  });

  testWidgets('a link for another number warns, and only connects once that number is typed in full', (tester) async {
    final repo = _WhatsApp(otherNumber: true);
    await pumpScreen(tester, const ConnectWhatsAppScreen(token: 'tok123'), overrides: [
      userProfileProvider.overrideWith(_Named.new),
      authUseCaseProvider.overrideWith(_SignedIn.new),
      growthRepositoryProvider.overrideWithValue(repo),
    ]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whatsapp-other-number-warning')), findsOneWidget);
    expect(find.textContaining('If someone sent you this link, stop here.'), findsOneWidget);
    // A tap alone connects nothing: the button waits for the number.
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('whatsapp-connect'))).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('whatsapp-connect')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repo.calls.containsKey('linkWhatsApp'), isFalse);

    await tester.enterText(find.byKey(const ValueKey('whatsapp-confirm-number')), '08012344567');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('whatsapp-connect')));
    await tester.tap(find.byKey(const ValueKey('whatsapp-connect')));
    await tester.pumpAndSettle();
    expect(repo.calls['linkWhatsApp'], {'token': 'tok123', 'confirmNumber': '08012344567'});
    expect(find.text('Connected. Go back to WhatsApp to continue.'), findsOneWidget);
  });

  testWidgets('typing a number that isn’t the link’s spends the link and says how to get a new one', (tester) async {
    final repo = _WhatsApp(otherNumber: true);
    await pumpScreen(tester, const ConnectWhatsAppScreen(token: 'tok123'), overrides: [
      userProfileProvider.overrideWith(_Named.new),
      authUseCaseProvider.overrideWith(_SignedIn.new),
      growthRepositoryProvider.overrideWithValue(repo),
    ]);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('whatsapp-confirm-number')), '08031234567');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('whatsapp-connect')));
    await tester.tap(find.byKey(const ValueKey('whatsapp-connect')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whatsapp-link-spent')), findsOneWidget);
    expect(find.byKey(const ValueKey('whatsapp-connect')), findsNothing);
    expect(find.byKey(const ValueKey('whatsapp-confirm-number')), findsNothing);
    expect(find.text('Connected. Go back to WhatsApp to continue.'), findsNothing);
  });

  testWidgets('an expired link says how to get a new one', (tester) async {
    await pumpScreen(tester, const ConnectWhatsAppScreen(token: 'old'), overrides: [
      userProfileProvider.overrideWith(_Profile.new),
      authUseCaseProvider.overrideWith(_SignedIn.new),
      growthRepositoryProvider.overrideWithValue(_WhatsApp(expired: true)),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('This link has expired. Send any message to Cleer on WhatsApp to get a new one.'), findsOneWidget);
    expect(find.byKey(const ValueKey('whatsapp-connect')), findsNothing);
  });

  testWidgets('a signed-out visitor is asked to sign in first and nothing is connected', (tester) async {
    final repo = _WhatsApp();
    await pumpScreen(tester, const ConnectWhatsAppScreen(token: 'tok123'), overrides: [
      userProfileProvider.overrideWith(_Profile.new),
      authUseCaseProvider.overrideWith(_SignedOut.new),
      growthRepositoryProvider.overrideWithValue(repo),
    ]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whatsapp-sign-in')), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets('settings invite a customer who is not connected to open the chat, and show the number once connected', (tester) async {
    Future<void> show(Map<String, dynamic> status) => pumpScreen(tester, const Scaffold(body: SingleChildScrollView(child: WhatsAppConnectionTile())),
        overrides: [growthRepositoryProvider.overrideWithValue(_WhatsApp(status: status))]);
    await show({'linked': false, 'chatNumber': '2348140779765'});
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whatsapp-hero')), findsOneWidget);
    expect(find.byKey(const ValueKey('whatsapp-open-chat')), findsOneWidget);
    expect(find.text('Check your deals in one tap'), findsOneWidget);

    await show({'linked': true, 'maskedNumber': '+234 80•• ••• 4567', 'chatNumber': '2348140779765'});
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whatsapp-hero')), findsNothing);
    expect(find.text('Connected · +234 80•• ••• 4567'), findsOneWidget);

    // Where Cleer's number isn't set (e.g. before WhatsApp launches there), the plain row stays and no button shows.
    await show({'linked': false});
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whatsapp-open-chat')), findsNothing);
  });

  testWidgets('the account card names whose Cleer account it is, with initials', (tester) async {
    await pumpScreen(tester, const ConnectWhatsAppScreen(token: 'tok123'), overrides: [
      userProfileProvider.overrideWith(_Named.new),
      authUseCaseProvider.overrideWith(_SignedIn.new),
      growthRepositoryProvider.overrideWithValue(_WhatsApp()),
    ]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whatsapp-account-card')), findsOneWidget);
    expect(find.text('TA'), findsOneWidget);
    expect(find.text('Cleer account: Tunde Adeyemi'), findsOneWidget);
  });

  testWidgets('the Cleer on WhatsApp page shows the banner, the status and Open WhatsApp; a failed read can be retried', (tester) async {
    Future<void> show(Map<String, dynamic> status) => pumpScreen(tester, const WhatsAppScreen(),
        overrides: [growthRepositoryProvider.overrideWithValue(_WhatsApp(status: status))]);
    await show({'linked': false, 'chatNumber': '2348140779765'});
    await tester.pumpAndSettle();
    expect(find.text('Cleer on WhatsApp'), findsWidgets);
    expect(find.text('Not connected. Message Cleer on WhatsApp to connect.'), findsOneWidget);
    expect(find.byKey(const ValueKey('whatsapp-open-chat')), findsOneWidget);
    expect(find.text('Free · takes 10 seconds'), findsOneWidget);

    await show({'linked': true, 'maskedNumber': '+234 80•• ••• 4567', 'chatNumber': '2348140779765'});
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whatsapp-hero')), findsOneWidget, reason: 'the page keeps its banner once connected');
    expect(find.text('Connected · +234 80•• ••• 4567'), findsOneWidget);

    await pumpScreen(tester, const WhatsAppScreen(key: ValueKey('offline')), overrides: [growthRepositoryProvider.overrideWithValue(_Offline())]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whatsapp-status-retry')), findsOneWidget);
  });

  testWidgets('WA-Connect: "Not me" connects nothing and opens Profile', (tester) async {
    final where = [GoRoute(path: '/profile', builder: (_, _) => const Text('PROFILE PAGE'))];
    final repo = _WhatsApp();
    await pumpScreen(tester, const ConnectWhatsAppScreen(token: 'tok123'), extraRoutes: where, overrides: [
      userProfileProvider.overrideWith(_Named.new), authUseCaseProvider.overrideWith(_SignedIn.new), growthRepositoryProvider.overrideWithValue(repo)]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('whatsapp-not-me')));
    await tester.pumpAndSettle();
    expect(find.text('PROFILE PAGE'), findsOneWidget);
    expect(repo.calls.containsKey('linkWhatsApp'), isFalse);
  });

  testWidgets('signed out, Sign in opens login and comes back to the same connect link', (tester) async {
    final where = [GoRoute(path: '/login', builder: (_, s) => Text('LOGIN PAGE ${s.uri.queryParameters['redirect-to']}'))];
    await pumpScreen(tester, const ConnectWhatsAppScreen(token: 'tok123'), extraRoutes: where, overrides: [
      userProfileProvider.overrideWith(_Profile.new), authUseCaseProvider.overrideWith(_SignedOut.new), growthRepositoryProvider.overrideWithValue(_WhatsApp())]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('whatsapp-sign-in')));
    await tester.pumpAndSettle();
    expect(find.text('LOGIN PAGE /w/tok123'), findsOneWidget);
  });

  testWidgets('Open WhatsApp starts a chat with Cleer’s own number (from the server), with "Hi Cleer" typed', (tester) async {
    final opened = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), (call) async {
      opened.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), null));
    await pumpScreen(tester, const WhatsAppScreen(), overrides: [
      growthRepositoryProvider.overrideWithValue(_WhatsApp(status: {'linked': false, 'chatNumber': '2348140779765'}))]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('whatsapp-open-chat')));
    await tester.pumpAndSettle();
    expect(opened, ['https://wa.me/2348140779765?text=Hi+Cleer']);
  });
}

class _Offline extends Fake implements GrowthRepository {
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async =>
      const Failure(DataFailure.unknown(code: 'NETWORK', message: 'No internet connection.'));
}
