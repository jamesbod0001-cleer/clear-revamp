import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

void main() {
  const link = 'https://testing.cleerpayments.com/r/abc123';

  test('the rider link opens a WhatsApp chat with the rider, with the message already written', () {
    final uri = riderWhatsAppUri('+234 816 630 7166', link, ref: 'QA1234')!;
    expect(uri.host, 'wa.me');
    expect(uri.path, '/2348166307166');
    expect(uri.queryParameters['text'], 'Cleer delivery QA1234. Open this link to update the delivery and share your location: $link');
    // A local number is sent as a Nigerian one; a number that cannot be a phone gets no WhatsApp button.
    expect(riderWhatsAppUri('08166307166', link)!.path, '/2348166307166');
    expect(riderWhatsAppUri('8166', link), isNull);
    expect(riderWhatsAppUri(null, link), isNull);
  });

  testWidgets('after a rider is assigned the sender can pass the link on in WhatsApp or copy it', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(body: Builder(builder: (context) => Center(child: TextButton(
        onPressed: () => showRiderLinkDialog(context, link, smsFailed: false, sentBySms: true, riderPhone: '+2348166307166', riderRef: 'QA1234'),
        child: const Text('open'),
      )))),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('We texted the rider this link'), findsOneWidget);
    expect(find.byKey(const ValueKey('rider-whatsapp')), findsOneWidget);
    expect(find.text('Send on WhatsApp'), findsOneWidget);
    expect(find.text(link), findsOneWidget);
    await snap(tester, 'rider-link-whatsapp');
  });

  testWidgets('with no usable phone number there is no WhatsApp button, only the link to copy', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(body: Builder(builder: (context) => Center(child: TextButton(onPressed: () => showRiderLinkDialog(context, link, smsFailed: true), child: const Text('open'))))),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rider-whatsapp')), findsNothing);
    expect(find.textContaining('We couldn’t text the rider'), findsOneWidget);
  });
}
