import 'package:cleer/ui/payment_links/pay_code/pay_code_entry_screen.dart';
import 'package:cleer/ui/payment_links/pay_code/qr_scan_target.dart';
import 'package:cleer_core/cleer_core.dart' show AppConfig;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'screenshots/harness.dart';

const _hosts = {'cleerpayments.com', 'app.cleerpayments.com'};
String? _t(String raw) => qrScanTarget(raw, hosts: _hosts);
const _tall = Size(390, 1600);

void main() {
  group('qrScanTarget', () {
    test('a payment link opens its checkout, marked as a QR scan', () {
      expect(
        _t('https://cleerpayments.com/p/tunde/headphones'),
        '/p/tunde/headphones?c=qr',
      );
      expect(
        _t('https://cleerpayments.com/p/tunde/headphones?c=video'),
        '/p/tunde/headphones?c=qr',
      );
      expect(
        _t('  https://app.cleerpayments.com/p/tunde/headphones/  '),
        '/p/tunde/headphones?c=qr',
      );
      expect(
        _t('https://CleerPayments.com/p/tunde/headphones'),
        '/p/tunde/headphones?c=qr',
      );
    });

    test('a storefront keeps where the code was printed', () {
      expect(
        _t('https://cleerpayments.com/s/tunde?from=badge'),
        '/s/tunde?from=badge',
      );
      expect(
        _t('https://cleerpayments.com/s/tunde?from=sticker'),
        '/s/tunde?from=sticker',
      );
      expect(
        _t('https://cleerpayments.com/s/tunde?from=poster'),
        '/s/tunde?from=poster',
      );
      expect(
        _t('https://cleerpayments.com/s/tunde?from=elsewhere&buy=1'),
        '/s/tunde',
      );
      expect(_t('https://cleerpayments.com/s/tunde'), '/s/tunde');
    });

    test('proof of delivery and agreements open their pages', () {
      expect(_t('https://cleerpayments.com/pod/AB12CD'), '/pod/AB12CD');
      expect(_t('https://app.cleerpayments.com/a/x7Yz9'), '/a/x7Yz9');
    });

    test('a /pay link opens the pay code page with a clean code', () {
      expect(
        _t('https://cleerpayments.com/pay?code=head45'),
        '/pay?code=HEAD45',
      );
      expect(_t('https://cleerpayments.com/pay?code=nope'), '/pay');
      expect(_t('https://cleerpayments.com/pay'), '/pay');
    });

    test('a bare pay code opens the pay code page', () {
      expect(_t('HEAD45'), '/pay?code=HEAD45');
      expect(_t('head-45'), '/pay?code=HEAD45');
      expect(_t(' HEAD 45 '), '/pay?code=HEAD45');
      expect(_t('HEAD'), isNull);
      expect(_t('12345'), isNull);
    });

    test('other hosts, http and other schemes are not Cleer', () {
      expect(_t('https://bad.example/p/tunde/headphones'), isNull);
      expect(
        _t('https://cleerpayments.com.evil.io/p/tunde/headphones'),
        isNull,
      );
      expect(_t('https://evilcleerpayments.com/p/tunde/headphones'), isNull);
      expect(
        _t('https://staging.cleerpayments.com/p/tunde/headphones'),
        isNull,
      );
      expect(_t('http://cleerpayments.com/p/tunde/headphones'), isNull);
      expect(_t('cleerpayments.com/p/tunde/headphones'), isNull);
      expect(_t('https://user@cleerpayments.com/p/tunde/headphones'), isNull);
      expect(_t('https://cleerpayments.com:8443/p/tunde/headphones'), isNull);
      expect(_t('javascript:alert(1)'), isNull);
      expect(_t('tel:+2348000000000'), isNull);
      expect(_t('https://wa.me/2348000000000'), isNull);
    });

    test('unknown Cleer paths and garbage are not Cleer', () {
      expect(_t(''), isNull);
      expect(_t('   '), isNull);
      expect(_t('hello there, pay me'), isNull);
      expect(_t('https://cleerpayments.com/'), isNull);
      expect(_t('https://cleerpayments.com/admin'), isNull);
      expect(_t('https://cleerpayments.com/p/tunde'), isNull);
      expect(_t('https://cleerpayments.com/p/tunde/headphones/extra'), isNull);
      expect(_t('https://cleerpayments.com/p/%2E%2E/headphones'), isNull);
      expect(_t('https://cleerpayments.com/s/tun%2Fde'), isNull);
      expect(_t('WIFI:S:shop;T:WPA;P:secret;;'), isNull);
    });

    test('the app accepts its own hosts', () {
      final hosts = cleerQrHosts();
      expect(hosts, contains(AppConfig.publicHost));
      expect(
        qrScanTarget('https://${AppConfig.publicHost}/p/a/b', hosts: hosts),
        '/p/a/b?c=qr',
      );
    });
  });

  group('QrScanScreen', () {
    testWidgets('without a camera it shows the paste fallback', (tester) async {
      await pumpScreen(
        tester,
        const QrScanScreen(cameraSupported: false),
        size: _tall,
      );
      await settle(tester);
      expect(find.byKey(const Key('qr-camera')), findsNothing);
      expect(find.byKey(const Key('qr-paste')), findsOneWidget);
      expect(find.byKey(const Key('qr-no-camera')), findsOneWidget);
      expect(find.byKey(const Key('qr-scan-instead')), findsNothing);
    });

    testWidgets('a camera that cannot start falls back to paste', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        QrScanScreen(
          camera: (_, onProblem) =>
              _FakeCamera(onTap: () => onProblem(QrCameraProblem.unavailable)),
        ),
        size: _tall,
      );
      await settle(tester);
      expect(find.byKey(const Key('qr-camera')), findsOneWidget);
      await tester.tap(find.byKey(const Key('fake-camera')));
      await settle(tester);
      expect(find.byKey(const Key('qr-camera')), findsNothing);
      expect(find.byKey(const Key('qr-paste')), findsOneWidget);
    });

    testWidgets('camera permission denied explains and offers paste', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        QrScanScreen(
          camera: (_, onProblem) =>
              _FakeCamera(onTap: () => onProblem(QrCameraProblem.denied)),
        ),
        size: _tall,
      );
      await settle(tester);
      await tester.tap(find.byKey(const Key('fake-camera')));
      await settle(tester);
      expect(find.byKey(const Key('qr-denied')), findsOneWidget);
      expect(find.text('Cleer can’t use your camera'), findsOneWidget);
      expect(find.byKey(const Key('qr-paste')), findsOneWidget);
    });

    testWidgets('a scanned Cleer code opens once, however often it is read', (
      tester,
    ) async {
      final host = AppConfig.publicHost;
      final opened = <String>[];
      await pumpScreen(
        tester,
        QrScanScreen(
          camera: (onScan, _) => _FakeCamera(
            onTap: () {
              for (var i = 0; i < 5; i++) {
                onScan('https://$host/p/tunde/headphones');
              }
            },
          ),
        ),
        size: _tall,
        extraRoutes: [
          GoRoute(
            path: '/p/:handle/:slug',
            builder: (_, state) {
              opened.add(state.uri.toString());
              return Text('checkout ${state.uri}');
            },
          ),
        ],
      );
      await settle(tester);
      await tester.tap(find.byKey(const Key('fake-camera')));
      await settle(tester);
      expect(find.text('checkout /p/tunde/headphones?c=qr'), findsOneWidget);
      expect(opened.toSet(), {'/p/tunde/headphones?c=qr'});
      expect(
        find
            .byType(Text)
            .evaluate()
            .where(
              (e) => (e.widget as Text).data?.startsWith('checkout') ?? false,
            )
            .length,
        1,
      );
    });

    testWidgets(
      'a scanned code from another site is refused and opens nothing',
      (tester) async {
        await pumpScreen(
          tester,
          QrScanScreen(
            camera: (onScan, _) => _FakeCamera(
              onTap: () => onScan('https://bad.example/p/tunde/headphones'),
            ),
          ),
          size: _tall,
        );
        await settle(tester);
        await tester.tap(find.byKey(const Key('fake-camera')));
        await settle(tester);
        expect(find.byKey(const Key('qr-not-cleer')), findsOneWidget);
        expect(
          find.text('This isn’t a Cleer code. Don’t pay through it.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('qr-camera')), findsOneWidget);
      },
    );

    testWidgets('paste a link instead keeps the old path', (tester) async {
      await pumpScreen(
        tester,
        QrScanScreen(camera: (_, __) => _FakeCamera(onTap: () {})),
        size: _tall,
      );
      await settle(tester);
      await tester.tap(find.byKey(const Key('qr-paste-instead')));
      await settle(tester);
      expect(find.byKey(const Key('qr-camera')), findsNothing);
      await tester.enterText(
        find.byKey(const Key('qr-paste')),
        'https://bad.example/p/tunde/headphones',
      );
      await tester.pump();
      expect(find.textContaining('isn’t a Cleer code'), findsOneWidget);
      await tester.tap(find.byKey(const Key('qr-scan-instead')));
      await settle(tester);
      expect(find.byKey(const Key('qr-camera')), findsOneWidget);
    });
  });
}

class _FakeCamera extends StatelessWidget {
  const _FakeCamera({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 200,
    child: ElevatedButton(
      key: const Key('fake-camera'),
      onPressed: onTap,
      child: const Text('camera'),
    ),
  );
}
