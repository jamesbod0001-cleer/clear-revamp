import 'dart:ui' show PlatformDispatcher;

import 'package:cleer/domain/services/contact_pick/contact_pick_stub.dart' if (dart.library.js_interop) 'package:cleer/domain/services/contact_pick/contact_pick_web.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:cleer_core/data/countries.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Someone the seller picked from their phone's contacts for Bring-2 ("In your contacts"). The number is used only on
/// this phone, to open that person's WhatsApp chat; Cleer is sent the first name alone and keeps no contact list.
class PhoneContact {
  const PhoneContact({required this.ref, required this.name, required this.whatsApp, this.number});
  /// The app's own reference for this pick, echoed back by the server with the message's link token.
  final String ref;
  final String name;
  /// International digits for wa.me (2348031234567), or null when the contact has no usable number.
  final String? whatsApp;
  /// The number exactly as it is saved in the phone book ("0803 123 4567", "+44 7700 900123").
  final String? number;
  String get firstName => name.trim().split(RegExp(r'\s+')).first;
}

/// A number as typed in a phone book, as international digits for a wa.me link. "+44 7700 900123" and "0044…" are
/// already international; a number starting with 0 is local to [regionIso] (the phone's region, Nigeria if unknown),
/// so a seller abroad with UK contacts gets 44…, and one in Lagos gets 234…. Null when it can't be a phone number.
String? whatsAppNumber(String raw, {String? regionIso}) {
  final t = raw.trim();
  var digits = t.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  if (t.startsWith('+')) {
    // international already
  } else if (digits.startsWith('00')) {
    digits = digits.substring(2);
  } else {
    // The phone's region when it is a country Cleer lists abroad; otherwise Nigeria (Cleer's home).
    final iso = (regionIso ?? '').toUpperCase();
    final abroad = countries.where((c) => c.iso == iso).firstOrNull;
    final dial = (abroad?.dial ?? CleerRules.homeDialCode).replaceAll('+', '');
    if (digits.startsWith(dial) && digits.length > dial.length + 8) {
      // typed with the country code but no +
    } else {
      digits = dial + (digits.startsWith('0') ? digits.substring(1) : digits);
    }
  }
  return digits.length >= 8 && digits.length <= 15 ? digits : null;
}

/// Opens the phone's own contact picker (no contacts permission: only the one picked person is shared with the app).
typedef PickPhoneContact = Future<PhoneContact?> Function();

var _picks = 0;

/// Whether this device can show a contact picker: the installed app on a phone always can; in a browser only where
/// the browser offers one (Chrome on Android today, not Safari on iPhone).
final contactPickerAvailableProvider = Provider<bool>((ref) => kIsWeb
    ? browserContactPickerAvailable
    : defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

final pickPhoneContactProvider = Provider<PickPhoneContact>((ref) => () async {
      final String name;
      final String? number;
      if (kIsWeb) {
        final c = await pickBrowserContact();
        if (c == null) return null;
        name = c.name;
        number = c.number;
      } else {
        final c = await FlutterNativeContactPicker().selectPhoneNumber();
        if (c == null) return null;
        name = (c.fullName ?? '').trim();
        number = c.selectedPhoneNumber ?? ((c.phoneNumbers ?? const <String>[]).isEmpty ? null : c.phoneNumbers!.first);
      }
      if (name.isEmpty && number == null) return null;
      _picks++;
      return PhoneContact(
        ref: 'k${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}$_picks',
        name: name.isEmpty ? number! : name,
        number: number,
        whatsApp: number == null ? null : whatsAppNumber(number, regionIso: PlatformDispatcher.instance.locale.countryCode),
      );
    });
