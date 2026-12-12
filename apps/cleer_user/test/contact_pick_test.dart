import 'package:cleer/domain/providers/bring/phone_contacts.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/agreement_review_step.dart' show LockPhoneField;
import 'package:cleer/ui/core/widgets/contact_pick_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

PhoneContact _contact(String? number) => PhoneContact(ref: 'k1', name: 'Tolu Ade', whatsApp: null, number: number);

String _typed(String text) =>
    const NigerianPhoneInputFormatter().formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text)).text;

void main() {
  group('a number taken from a picked contact', () {
    test('however it is saved in the phone book, a Nigerian mobile comes out the same', () {
      for (final saved in ['0803 123 4567', '+234 803 123 4567', '2348031234567', '0803-123-4567', '(0803) 1234567']) {
        expect(numberFromContact(_contact(saved)).e164, '+2348031234567', reason: saved);
      }
    });

    test('a contact with no number, or a number that is not a Nigerian mobile, says so in plain words', () {
      expect(numberFromContact(_contact(null)), (e164: null, problem: 'That contact has no phone number saved. Type the number instead.'));
      expect(numberFromContact(_contact('  ')).e164, isNull);
      expect(numberFromContact(_contact('+44 7700 900123')), (e164: null, problem: 'That contact’s number isn’t a Nigerian mobile number. Type the number instead.'));
      expect(numberFromContact(_contact('01 234 5678')).e164, isNull, reason: 'a Lagos landline');
    });

    test('where the field takes any country, a number abroad is kept', () {
      expect(numberFromContact(_contact('+44 7700 900123'), nigerianOnly: false).e164, '+447700900123');
    });
  });

  group('typing and pasting into the +234 field', () {
    test('typing is as before: digits only, eleven at most', () {
      expect(_typed('08031234567'), '08031234567');
      expect(_typed('8031234567'), '8031234567');
      expect(_typed('080312345678'), '08031234567', reason: 'a twelfth digit is not taken');
      expect(_typed('0803 abc'), '0803');
    });

    test('a number pasted with the country code is not cut off halfway', () {
      expect(_typed('+234 803 123 4567'), '8031234567');
      expect(_typed('2348031234567'), '8031234567');
      expect(_typed('+234 (0) 803 123 4567'), '8031234567');
    });
  });

  group('the contacts button', () {
    Future<void> open(WidgetTester tester, {required bool available, PhoneContact? picks, bool fails = false, required ValueChanged<String> onChanged}) =>
        pumpScreen(tester, Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: LockPhoneField(initial: '', help: 'Only this number can open the link.', onChanged: onChanged))), overrides: [
          ...guestOverrides,
          contactPickerAvailableProvider.overrideWithValue(available),
          pickPhoneContactProvider.overrideWithValue(() async => fails ? throw StateError('no picker') : picks),
        ]);

    testWidgets('picking a contact fills the number in, with nothing typed', (tester) async {
      String? got;
      await open(tester, available: true, picks: _contact('0803 123 4567'), onChanged: (v) => got = v);
      await tester.tap(find.byKey(const Key('pickContact')));
      await tester.pumpAndSettle();
      expect(got, '+2348031234567');
      expect(find.text('+2348031234567'), findsOneWidget);
    });

    testWidgets('a contact with no number leaves the field alone and says why', (tester) async {
      String? got;
      await open(tester, available: true, picks: _contact(null), onChanged: (v) => got = v);
      await tester.tap(find.byKey(const Key('pickContact')));
      await tester.pumpAndSettle();
      expect(got, isNull);
      expect(find.text('That contact has no phone number saved. Type the number instead.'), findsOneWidget);
    });

    testWidgets('closing the picker without choosing changes nothing', (tester) async {
      String? got;
      await open(tester, available: true, picks: null, onChanged: (v) => got = v);
      await tester.tap(find.byKey(const Key('pickContact')));
      await tester.pumpAndSettle();
      expect(got, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('if contacts cannot be opened, the person is told to type the number', (tester) async {
      await open(tester, available: true, fails: true, onChanged: (_) {});
      await tester.tap(find.byKey(const Key('pickContact')));
      await tester.pumpAndSettle();
      expect(find.text('We couldn’t open your contacts. Type the number instead.'), findsOneWidget);
    });

    testWidgets('where the device has no contact picker (Safari on iPhone), there is no button, only the field', (tester) async {
      await open(tester, available: false, onChanged: (_) {});
      expect(find.byKey(const Key('pickContact')), findsNothing);
      expect(find.byType(TextFormField), findsOneWidget);
    });
  });
}
