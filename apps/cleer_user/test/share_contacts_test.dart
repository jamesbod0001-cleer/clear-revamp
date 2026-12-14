import 'package:cleer/domain/providers/bring/phone_contacts.dart';
import 'package:cleer/ui/storefront/share/phone_numbers.dart';
import 'package:cleer/ui/storefront/share/share_contacts_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  test('pasted text becomes international numbers with repeats and words dropped', () {
    expect(parsePhoneNumbers('0803 123 4567, +234 803 123 4567\n08031234568 abc'), ['+2348031234567', '+2348031234568']);
    expect(parsePhoneNumbers('08031234567 08051234567'), ['+2348031234567', '+2348051234567']);
    expect(parsePhoneNumbers('Mum: (0803) 123-4567; UK +44 7700 900123'), ['+2348031234567', '+447700900123']);
    expect(parsePhoneNumbers('call me 12345, thanks'), isEmpty);
    expect(parsePhoneNumbers(''), isEmpty);
    // A phone set to English (US) in Lagos: a number starting with 0 is Nigerian, not American.
    expect(parsePhoneNumbers('0803 123 4567', regionIso: 'US'), ['+2348031234567']);
    expect(parsePhoneNumbers('07700 900123', regionIso: 'GB'), ['+447700900123']);
  });

  test('the WhatsApp link carries the number without its plus and the message', () {
    final link = waLink('+2348031234567', 'Shop with me: https://x.test/s/ada');
    expect(link.host, 'wa.me');
    expect(link.path, '/2348031234567');
    expect(link.queryParameters['text'], 'Shop with me: https://x.test/s/ada');
  });

  Future<List<Uri>> open(WidgetTester tester, {required bool canPick, PhoneContact? contact, bool opens = true}) async {
    final opened = <Uri>[];
    await pumpScreen(
      tester,
      ShareContactsScreen(
        shopName: 'Ada Wigs',
        shopUrl: 'https://x.test/s/ada',
        canPick: canPick,
        pick: () async => contact,
        open: (link) async {
          opened.add(link);
          return opens;
        },
      ),
      size: const Size(430, 1700),
    );
    return opened;
  }

  testWidgets('where contacts cannot be opened the pick button is absent and pasted numbers get a Send row each', (tester) async {
    final opened = await open(tester, canPick: false);
    expect(find.byKey(const Key('share-pick')), findsNothing);
    expect(find.byKey(const Key('share-paste')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('share-paste')), '0803 123 4567, 08051234567, 0803 123 4567');
    await settle(tester);
    await tester.tap(find.byKey(const Key('share-add-numbers')));
    await settle(tester);
    expect(find.text('2 people'), findsOneWidget);
    expect(find.text('0 of 2 sent'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-send-+2348031234567')));
    await settle(tester);
    expect(opened.single.path, '/2348031234567');
    expect(opened.single.queryParameters['text'], contains('https://x.test/s/ada'));
    expect(find.byKey(const ValueKey('share-sent-+2348031234567')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-send-+2348051234567')), findsOneWidget);
    expect(find.text('1 of 2 sent'), findsOneWidget);
    await snap(tester, 'share_contacts');

    await tester.tap(find.byKey(const ValueKey('share-remove-+2348051234567')));
    await settle(tester);
    expect(find.text('1 person'), findsOneWidget);
  });

  testWidgets('a person picked from contacts is listed by name, once', (tester) async {
    await open(tester, canPick: true, contact: const PhoneContact(ref: 'k1', name: 'Bola Ade', whatsApp: '2348031234567', number: '0803 123 4567'));
    await tester.tap(find.byKey(const Key('share-pick')));
    await settle(tester);
    expect(find.text('Bola Ade'), findsOneWidget);
    expect(find.text('+2348031234567'), findsOneWidget);
    await tester.tap(find.byKey(const Key('share-pick')));
    await settle(tester);
    expect(find.text('Bola Ade'), findsOneWidget);
    expect(find.text('Already on your list.'), findsOneWidget);
  });

  testWidgets('when WhatsApp cannot open, the message is copied and the person is not marked sent', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await open(tester, canPick: false, opens: false);
    await tester.enterText(find.byKey(const Key('share-paste')), '08031234567');
    await settle(tester);
    await tester.tap(find.byKey(const Key('share-add-numbers')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('share-send-+2348031234567')));
    await settle(tester);
    expect(find.byKey(const ValueKey('share-sent-+2348031234567')), findsNothing);
    expect(find.text('Message copied. Paste it into WhatsApp.'), findsOneWidget);
    expect(copied, contains('https://x.test/s/ada'));
  });
}
