import 'package:cleer/domain/providers/bring/phone_contacts.dart' show whatsAppNumber;

final _run = RegExp(r'\+?\d[\d \-().]*\d');

/// One number as saved or typed, as an international number (+2348031234567), or null when it cannot be one.
/// Many phones in Nigeria are set to "English (United States)", and no American or Canadian number starts with 0,
/// so a number starting with 0 on such a phone is read as Nigerian instead of American.
String? internationalNumber(String raw, {String? regionIso}) {
  final t = raw.trim();
  final local = !t.startsWith('+') && !t.startsWith('00') && t.replaceAll(RegExp(r'[^0-9]'), '').startsWith('0');
  final iso = (regionIso ?? '').toUpperCase();
  final n = whatsAppNumber(t, regionIso: local && (iso == 'US' || iso == 'CA') ? null : regionIso);
  return n != null && n.length >= 10 ? '+$n' : null;
}

/// The phone numbers in text a seller typed or pasted, as international numbers (+2348031234567). A number starting
/// with 0 is local to [regionIso] (Nigeria if unknown). Anything that is not a number is ignored and repeats are
/// dropped, so a list copied from a note or a chat can be pasted as it is.
List<String> parsePhoneNumbers(String pasted, {String? regionIso}) {
  final found = <String>{};
  void take(String piece) {
    for (final m in _run.allMatches(piece)) {
      final n = internationalNumber(m.group(0)!, regionIso: regionIso);
      if (n != null) found.add(n);
    }
  }

  for (final piece in pasted.split(RegExp(r'[,;\n\r\t/|]+'))) {
    // Two numbers with only a space between them read as one run that is too long: take each word alone then.
    final digits = piece.replaceAll(RegExp(r'[^0-9]'), '').length;
    if (digits > 15) {
      piece.trim().split(RegExp(r'\s+')).forEach(take);
    } else {
      take(piece);
    }
  }
  return found.toList();
}

/// The link that opens one person's WhatsApp chat with [text] already typed.
Uri waLink(String number, String text) => Uri.https('wa.me', '/${number.replaceAll(RegExp(r'[^0-9]'), '')}', {'text': text});
