import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show nigerianPhoneOk, mobileNumberOk;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Nigeria's 36 states and the FCT, as couriers name them.
const nigerianStates = [
  'Abia', 'Adamawa', 'Akwa Ibom', 'Anambra', 'Bauchi', 'Bayelsa', 'Benue', 'Borno', 'Cross River', 'Delta', 'Ebonyi', 'Edo', 'Ekiti',
  'Enugu', 'FCT Abuja', 'Gombe', 'Imo', 'Jigawa', 'Kaduna', 'Kano', 'Katsina', 'Kebbi', 'Kogi', 'Kwara', 'Lagos', 'Nasarawa', 'Niger',
  'Ogun', 'Ondo', 'Osun', 'Oyo', 'Plateau', 'Rivers', 'Sokoto', 'Taraba', 'Yobe', 'Zamfara',
];

/// An address a courier can actually find in Nigeria: a street and area, the nearest landmark (many streets have no
/// numbers), the state, and a phone that reaches the person. Used for a buyer's delivery address and a shop's pickup.
/// The landmark as couriers read it: “near Tinubu Square”. People often type “Near …” or “Opposite …” themselves,
/// which is kept as typed rather than becoming “near Near …”.
String landmarkPhrase(String landmark) =>
    RegExp(r'^(near|opposite|beside|behind|by|off|after|before|close to|inside|at)\b', caseSensitive: false).hasMatch(landmark.trim()) ? landmark.trim() : 'near ${landmark.trim()}';

class DeliveryAddressForm extends StatefulWidget {
  const DeliveryAddressForm({super.key, this.nameLabel, this.initialName, this.initialPhone, this.onChanged, this.enabled = true, this.askSecondPhone = false});
  final String? nameLabel, initialName, initialPhone;
  final VoidCallback? onChanged;
  final bool enabled;
  /// Ask for a second number the courier can try when the first is off (common here).
  final bool askSecondPhone;
  @override
  State<DeliveryAddressForm> createState() => DeliveryAddressFormState();
}

/// Any address form whose current value can be read: the Nigerian one and the one for abroad.
abstract interface class PlaceSource {
  /// The address in the shape the server takes, or null while something it needs is missing.
  Map<String, dynamic>? get place;
}

class DeliveryAddressFormState extends State<DeliveryAddressForm> implements PlaceSource {
  late final _name = TextEditingController(text: widget.initialName), _phone = TextEditingController(text: widget.initialPhone);
  final _street = TextEditingController(), _landmark = TextEditingController(), _altPhone = TextEditingController();
  String? _state;

  /// The address in the shape the server takes, or null until there is a street, a state and a phone number.
  @override
  Map<String, dynamic>? get place {
    final street = _street.text.trim(), landmark = _landmark.text.trim(), phone = _phone.text.replaceAll(RegExp(r'[\s-]'), '');
    final alt = _altPhone.text.replaceAll(RegExp(r'[\s-]'), '');
    // Couriers only take Nigerian numbers, and the server refuses others: caught while typing, not at booking.
    if (street.length < 8 || _state == null || !nigerianPhoneOk(phone)) return null;
    if (alt.isNotEmpty && !nigerianPhoneOk(alt)) return null;
    final name = _name.text.trim();
    return {
      'name': name.isEmpty ? street : name,
      'address': [street, if (landmark.isNotEmpty) landmarkPhrase(landmark), _state].join(', '),
      'state': _state,
      'phone': phone,
      if (alt.isNotEmpty) 'altPhone': alt,
    };
  }

  void _changed() {
    setState(() {});
    widget.onChanged?.call();
  }

  /// Fills the form from an address saved before ("Use my last address"). The whole address goes in the street box.
  void fill(Map<String, dynamic> p) {
    _name.text = '${p['name'] ?? _name.text}';
    _street.text = '${p['address'] ?? ''}';
    _landmark.text = '';
    final st = '${p['state'] ?? ''}';
    _state = nigerianStates.contains(st) ? st : (st == 'FCT' ? 'FCT Abuja' : _state);
    if (p['phone'] != null) _phone.text = '${p['phone']}'.replaceFirst('+234', '0');
    if (p['altPhone'] != null) _altPhone.text = '${p['altPhone']}'.replaceFirst('+234', '0');
    _changed();
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _street, _landmark, _altPhone]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController c, String label, {TextInputType? type, List<TextInputFormatter>? formatters, TextCapitalization caps = TextCapitalization.words, String? error}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(controller: c, enabled: widget.enabled, keyboardType: type, inputFormatters: formatters, textCapitalization: caps, onChanged: (_) => _changed(), decoration: InputDecoration(labelText: label, errorText: error)),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      field(_name, widget.nameLabel ?? tr.deliveryRecipientName),
      field(_street, tr.deliveryStreet),
      field(_landmark, tr.deliveryLandmark),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DropdownButtonFormField<String>(
          key: const ValueKey('delivery-state'),
          initialValue: _state,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr.deliveryState),
          items: [for (final s in nigerianStates) DropdownMenuItem(value: s, child: Text(s))],
          onChanged: widget.enabled ? (v) { _state = v; _changed(); } : null,
        ),
      ),
      field(_phone, tr.deliveryPhone, type: TextInputType.phone, formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ -]'))], caps: TextCapitalization.none,
          error: _phone.text.trim().length >= 10 && !nigerianPhoneOk(_phone.text) ? tr.shipBuyerPhoneInvalid : null),
      if (widget.askSecondPhone)
        field(_altPhone, tr.deliverySecondPhone, type: TextInputType.phone, formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ -]'))], caps: TextCapitalization.none,
            error: _altPhone.text.trim().length >= 10 && !nigerianPhoneOk(_altPhone.text) ? tr.shipBuyerPhoneInvalid : null),
    ]);
  }
}

/// Countries a parcel can be sent to through Cleer, and whether their post uses a postcode. Same list as the server
/// (amplify/functions/shared/courier-quote.ts ABROAD_COUNTRIES).
const abroadCountries = <(String, String, bool)>[
  ('GB', 'United Kingdom', true), ('US', 'United States', true), ('CA', 'Canada', true), ('IE', 'Ireland', true), ('DE', 'Germany', true),
  ('FR', 'France', true), ('NL', 'Netherlands', true), ('BE', 'Belgium', true), ('IT', 'Italy', true), ('ES', 'Spain', true), ('SE', 'Sweden', true),
  ('NO', 'Norway', true), ('FI', 'Finland', true), ('DK', 'Denmark', true), ('CH', 'Switzerland', true), ('AU', 'Australia', true),
  ('NZ', 'New Zealand', true), ('AE', 'United Arab Emirates', false), ('QA', 'Qatar', false), ('SA', 'Saudi Arabia', true),
  ('ZA', 'South Africa', true), ('GH', 'Ghana', false), ('KE', 'Kenya', true), ('CN', 'China', true),
];

/// An address outside Nigeria a carrier can deliver to: who receives it, the country, street, town, postcode where the
/// country uses one, and a phone with its country code (plus an email, so the receiver can be sent the tracking link).
class AbroadAddressForm extends StatefulWidget {
  const AbroadAddressForm({super.key, this.onChanged, this.initialName});
  final VoidCallback? onChanged;
  final String? initialName;
  @override
  State<AbroadAddressForm> createState() => AbroadAddressFormState();
}

class AbroadAddressFormState extends State<AbroadAddressForm> implements PlaceSource {
  late final _name = TextEditingController(text: widget.initialName);
  final _street = TextEditingController(), _city = TextEditingController(), _postcode = TextEditingController(), _phone = TextEditingController(), _email = TextEditingController();
  String? _country;

  bool get _needsPostcode => abroadCountries.firstWhere((c) => c.$1 == _country, orElse: () => ('', '', false)).$3;
  String get _phoneDigits => _phone.text.replaceAll(RegExp(r'[\s-]'), '');
  bool get _phoneOk => mobileNumberOk(_phoneDigits) && _phoneDigits.startsWith('+') && !_phoneDigits.startsWith('+234');
  bool get _emailOk => _email.text.trim().isEmpty || RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_email.text.trim());

  @override
  Map<String, dynamic>? get place {
    final name = _name.text.trim(), street = _street.text.trim(), city = _city.text.trim(), postcode = _postcode.text.trim();
    if (_country == null || name.length < 2 || street.length < 5 || city.length < 2 || (_needsPostcode && postcode.length < 2) || !_phoneOk || !_emailOk) return null;
    return {
      'name': name, 'address': street, 'city': city, 'country': _country,
      if (postcode.isNotEmpty) 'postcode': postcode,
      'phone': _phoneDigits,
      if (_email.text.trim().isNotEmpty) 'email': _email.text.trim(),
    };
  }

  void _changed() {
    setState(() {});
    widget.onChanged?.call();
  }

  @override
  void dispose() {
    for (final c in [_name, _street, _city, _postcode, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController c, String label, {TextInputType? type, TextCapitalization caps = TextCapitalization.words, String? error, String? hint}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(controller: c, keyboardType: type, textCapitalization: caps, onChanged: (_) => _changed(), decoration: InputDecoration(labelText: label, errorText: error, hintText: hint)),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      field(_name, tr.abroadReceiverName),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DropdownButtonFormField<String>(
          key: const ValueKey('abroad-country'),
          initialValue: _country,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr.abroadCountry),
          items: [for (final c in abroadCountries) DropdownMenuItem(value: c.$1, child: Text(c.$2))],
          onChanged: (v) { _country = v; _changed(); },
        ),
      ),
      field(_street, tr.abroadStreet),
      field(_city, tr.abroadCity),
      if (_needsPostcode) field(_postcode, tr.abroadPostcode, caps: TextCapitalization.characters),
      field(_phone, tr.abroadPhone, type: TextInputType.phone, caps: TextCapitalization.none, hint: '+44 7700 900123',
          error: _phoneDigits.length >= 8 && !_phoneOk ? tr.abroadPhoneInvalid : null),
      field(_email, tr.abroadEmail, type: TextInputType.emailAddress, caps: TextCapitalization.none, error: _emailOk ? null : tr.abroadEmailInvalid),
    ]);
  }
}
