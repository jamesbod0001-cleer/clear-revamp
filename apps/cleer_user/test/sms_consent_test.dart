import 'package:cleer/ui/auth/widgets/sms_consent_dialog.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  test(
    'consent metadata is scoped to the request and cannot leak into another send',
    () async {
      expect(SmsConsentContext.metadata, isEmpty);
      await SmsConsentContext.run(() async {
        await Future<void>.delayed(Duration.zero);
        expect(
          SmsConsentContext.metadata['smsConsentVersion'],
          SmsConsentContext.version,
        );
        expect(
          DateTime.tryParse(SmsConsentContext.metadata['smsConsentAt']!),
          isNotNull,
        );
      });
      expect(SmsConsentContext.metadata, isEmpty);
    },
  );
  testWidgets(
    'declining SMS sends nothing; explicit consent carries request metadata',
    (tester) async {
      var sent = 0;
      Map<String, String>? metadata;
      await pumpScreen(
        tester,
        Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => withSmsConsent(
                tester.element(find.byType(Scaffold)),
                () async {
                  sent++;
                  metadata = SmsConsentContext.metadata;
                },
              ),
              child: const Text('Request code'),
            ),
          ),
        ),
        size: const Size(900, 1000),
      );
      await tester.tap(find.text('Request code'));
      await settle(tester);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, false);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Send code'),
            )
            .onPressed,
        isNull,
      );
      await snap(tester, 'sms-consent-unchecked');
      await tester.tap(find.text('Not now'));
      await settle(tester);
      expect(sent, 0);
      await tester.tap(find.text('Request code'));
      await settle(tester);
      await tester.tap(find.byType(Checkbox));
      await settle(tester);
      await snap(tester, 'sms-consent-checked');
      await tester.tap(find.text('Send code'));
      await settle(tester);
      expect(sent, 1);
      expect(metadata?['smsConsentVersion'], SmsConsentContext.version);
      expect(SmsConsentContext.metadata, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('SMS disclosure fits a narrow mobile viewport', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: SmsConsentDialog()),
      size: const Size(360, 740),
    );
    expect(find.text('SMS terms'), findsOneWidget);
    expect(find.text('SMS privacy'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
