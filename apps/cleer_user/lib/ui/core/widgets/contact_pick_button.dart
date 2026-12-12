import 'package:cleer/domain/providers/bring/phone_contacts.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart' show lockPhoneE164, nigerianLocalDigits;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A phone number taken from a picked contact, for a field that wants a number. [e164] is "+2348031234567" (or
/// another country's number where the field allows one); [problem] says, in words for the person, why there is none.
({String? e164, String? problem}) numberFromContact(PhoneContact contact, {bool nigerianOnly = true}) {
  final saved = (contact.number ?? '').trim();
  if (saved.isEmpty) return (e164: null, problem: tr.contactNoNumber);
  final e164 = lockPhoneE164(saved);
  if (e164 == null || (nigerianOnly && !e164.startsWith('+234'))) return (e164: null, problem: tr.contactNotNigerian);
  return (e164: e164, problem: null);
}

/// For a field that shows "+234" in front and takes the rest. Typing is unchanged; a pasted number in any usual
/// form ("+234 803 123 4567", "2348031234567", "0803-123-4567") becomes the digits the field expects, where the
/// plain digit limit used to cut a pasted "+234…" number off halfway.
class NigerianPhoneInputFormatter extends TextInputFormatter {
  const NigerianPhoneInputFormatter();
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    // More than a local number can hold, and it starts with the country code: pasted (or typed) with 234 in front.
    if (digits.length > 11 && digits.startsWith('234')) digits = nigerianLocalDigits(digits);
    if (digits.length > 11) digits = digits.substring(0, 11);
    return digits == newValue.text ? newValue : TextEditingValue(text: digits, selection: TextSelection.collapsed(offset: digits.length));
  }
}

/// "Choose from your contacts", for the end of a phone field. It opens the phone's own picker: the person chooses one
/// contact and only that one reaches the app, with no permission to read the contact list. Shown only where a picker
/// exists (the installed app; Chrome on Android in a browser), so a browser without one just has the field.
class ContactPickButton extends ConsumerWidget {
  const ContactPickButton({super.key, required this.onPicked, required this.onProblem});
  final ValueChanged<PhoneContact> onPicked;
  final ValueChanged<String> onProblem;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(contactPickerAvailableProvider)) return const SizedBox.shrink();
    return IconButton(
      key: const Key('pickContact'),
      tooltip: tr.contactsChoose,
      icon: const PhosphorIcon(PhosphorIconsRegular.addressBook),
      onPressed: () async {
        try {
          final contact = await ref.read(pickPhoneContactProvider)();
          if (contact != null) onPicked(contact);
        } catch (_) {
          onProblem(tr.contactsUnavailable);
        }
      },
    );
  }
}
