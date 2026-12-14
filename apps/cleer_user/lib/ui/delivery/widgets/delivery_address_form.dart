import 'package:cleer/domain/policies/abroad_address.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show nigerianPhoneOk;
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
  const DeliveryAddressForm({super.key, this.nameLabel, this.initialName, this.initialPhone, this.initialState, this.onChanged, this.enabled = true, this.askSecondPhone = false});
  final String? nameLabel, initialName, initialPhone;
  /// A state to start with (the buyer can change it), such as the one they last searched in.
  final String? initialState;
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
  late final _name = TextEditingController(text: widget.initialName), 
      // Couriers only take Nigerian numbers: an account number from elsewhere is left out, not shown as an error.
      _phone = TextEditingController(text: nigerianPhoneOk((widget.initialPhone ?? '').replaceAll(RegExp(r'[\s-]'), '')) ? widget.initialPhone : '');
  final _street = TextEditingController(), _landmark = TextEditingController(), _altPhone = TextEditingController();
  late String? _state = nigerianStates.contains(widget.initialState) ? widget.initialState : null;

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

  /// Starts the State box with a likely state when the buyer has not chosen one. They can change it.
  void suggestState(String state) {
    if (_state != null || !nigerianStates.contains(state)) return;
    _state = state;
    _changed();
  }

  /// Fills the form from an address saved before ("Use my last address"). A saved address is one line, "street,
  /// landmark, state": the state goes back to its own box, and so does the landmark when the line has one.
  void fill(Map<String, dynamic> p) {
    _name.text = '${p['name'] ?? _name.text}';
    final st = '${p['state'] ?? ''}';
    _state = nigerianStates.contains(st) ? st : (st == 'FCT' ? 'FCT Abuja' : _state);
    final parts = '${p['address'] ?? ''}'.split(', ').where((x) => x.trim().isNotEmpty).toList();
    if (parts.length > 1 && (parts.last == st || parts.last == _state)) parts.removeLast();
    final hasLandmark = parts.length > 1 && landmarkPhrase(parts.last) == parts.last.trim();
    _landmark.text = hasLandmark ? parts.removeLast().trim() : '';
    _street.text = parts.join(', ');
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
/// (amplify/functions/shared/courier-quote.ts ABROAD_COUNTRIES), from the per-country formats in abroad_address.dart.
List<(String, String, bool)> get abroadCountries => [for (final f in abroadFormats) (f.code, f.name, f.usesPostcode)];

/// An address outside Nigeria a carrier can deliver to, in the way that country writes addresses: the boxes, their
/// names and the checks come from [abroadFormatFor] (one place for every country). The country is picked on its own
/// screen with a search ([AbroadCountryScreen]).
class AbroadAddressForm extends StatefulWidget {
  const AbroadAddressForm({super.key, this.onChanged, this.initialName});
  final VoidCallback? onChanged;
  final String? initialName;
  @override
  State<AbroadAddressForm> createState() => AbroadAddressFormState();
}

class AbroadAddressFormState extends State<AbroadAddressForm> implements PlaceSource {
  final _controllers = <AddrField, TextEditingController>{};
  String? _country;
  String? _region;

  AbroadFormat? get _format => abroadFormatFor(_country);
  TextEditingController _c(AddrField f) =>
      _controllers.putIfAbsent(f, () => TextEditingController(text: f == AddrField.name ? widget.initialName : null));
  String _v(AddrField f) => _controllers[f]?.text ?? '';

  @override
  Map<String, dynamic>? get place {
    final f = _format;
    if (f == null) return null;
    return composeAbroadPlace(f, {for (final s in f.fields) s.field: s.field == AddrField.region ? (_region ?? '') : _v(s.field)});
  }

  void _changed() {
    setState(() {});
    widget.onChanged?.call();
  }

  Future<void> _pickCountry() async {
    final code = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => AbroadCountryScreen(selected: _country)));
    if (code == null || !mounted || code == _country) return;
    _country = code;
    _region = null;
    _changed();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  String? _error(AbroadFormat f, AddrField field) {
    final t = _v(field).trim();
    switch (field) {
      case AddrField.phone:
        return t.replaceAll(RegExp(r'[^\d+]'), '').length >= 8 && internationalPhone(t) == null ? tr.abroadPhoneInvalid : null;
      case AddrField.email:
        return t.isEmpty || RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(t) ? null : tr.abroadEmailInvalid;
      case AddrField.postcode:
        if (t.length < (f.code == 'CA' ? 6 : 5)) return null;
        return switch (postcodeProblem(f.code, t, region: _region)) {
          PostcodeProblem.wrongRegion => f.code == 'US' ? tr.xtraAddrZipWrongState : tr.xtraAddrPostalWrongProvince,
          PostcodeProblem.format => switch (f.code) { 'US' => tr.xtraAddrZipFormat, 'CA' => tr.xtraAddrPostalFormat, 'DE' => tr.xtraAddrPlzFormat, _ => tr.xtraAddrPostcodeFormat },
          _ => null,
        };
      case AddrField.digitalAddress:
        return t.length >= 6 && ghanaDigitalAddress(t) == null ? tr.xtraAddrGhDigitalInvalid : null;
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _format;
    Widget field(AddrFieldSpec s) {
      if (s.field == AddrField.region && f!.regions.isNotEmpty) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DropdownButtonFormField<String>(
            key: ValueKey('abroad-region-${f.code}'),
            initialValue: _region,
            isExpanded: true,
            decoration: InputDecoration(labelText: abroadLabel(s.label)),
            items: [for (final r in f.regions) DropdownMenuItem(value: r, child: Text(r))],
            onChanged: (v) { _region = v; _changed(); },
          ),
        );
      }
      final phone = s.field == AddrField.phone, email = s.field == AddrField.email;
      final code = s.field == AddrField.postcode || s.field == AddrField.digitalAddress;
      final help = s.field == AddrField.postcode
          ? switch (f!.postcodeHelp) { PostcodeHelp.fiveDigits => tr.xtraAddrFiveDigits, PostcodeHelp.canadian => tr.xtraAddrLikeA1a, null => null }
          : s.field == AddrField.digitalAddress ? tr.xtraAddrGhDigitalHelp : null;
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          key: ValueKey('abroad-${s.field.name}'),
          controller: _c(s.field),
          keyboardType: phone ? TextInputType.phone : email ? TextInputType.emailAddress : null,
          textCapitalization: phone || email ? TextCapitalization.none : code ? TextCapitalization.characters : TextCapitalization.words,
          onChanged: (_) => _changed(),
          decoration: InputDecoration(
            labelText: abroadLabel(s.label),
            helperText: help,
            hintText: phone ? '+44 7700 900123' : null,
            errorText: _error(f!, s.field),
          ),
        ),
      );
    }

    final note = f?.note;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (f == null) Padding(padding: const EdgeInsets.only(bottom: 8), child: TextField(controller: _c(AddrField.name), textCapitalization: TextCapitalization.words, onChanged: (_) => _changed(), decoration: InputDecoration(labelText: tr.abroadReceiverName))),
      if (f != null) field(f.fields.first),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          key: const ValueKey('abroad-country'),
          onTap: _pickCountry,
          child: InputDecorator(
            decoration: InputDecoration(labelText: tr.abroadCountry, suffixIcon: const Icon(Icons.chevron_right)),
            isEmpty: f == null,
            child: Text(f?.name ?? ''),
          ),
        ),
      ),
      if (f != null) for (final s in f.fields.skip(1)) field(s),
      if (note != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(abroadNote(note), key: const ValueKey('abroad-format-note'), style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey700)),
        ),
    ]);
  }
}

/// What each box is called, in the chosen language.
String abroadLabel(AddrLabel l) => switch (l) {
      AddrLabel.receiverName => tr.abroadReceiverName,
      AddrLabel.street => tr.abroadStreet,
      AddrLabel.streetOptional => tr.xtraAddrStreetOptional,
      AddrLabel.streetAndHouse => tr.xtraAddrStreetAndHouse,
      AddrLabel.aptSuiteUnit => tr.xtraAddrAptSuiteUnit,
      AddrLabel.unitOrApartment => tr.xtraAddrUnitOrApartment,
      AddrLabel.addressLine2 => tr.xtraAddrLine2,
      AddrLabel.houseNumber => tr.xtraAddrHouseNumber,
      AddrLabel.buildingOrVilla => tr.xtraAddrBuilding,
      AddrLabel.flatOrOffice => tr.xtraAddrFlat,
      AddrLabel.areaOrCommunity => tr.xtraAddrArea,
      AddrLabel.state => tr.xtraAddrState,
      AddrLabel.province => tr.xtraAddrProvince,
      AddrLabel.emirate => tr.xtraAddrEmirate,
      AddrLabel.region => tr.xtraAddrRegion,
      AddrLabel.city => tr.xtraAddrCity,
      AddrLabel.townOrCity => tr.abroadCity,
      AddrLabel.postcode => tr.abroadPostcode,
      AddrLabel.zipCode => tr.xtraAddrZip,
      AddrLabel.postalCode => tr.xtraAddrPostalCode,
      AddrLabel.plz => tr.xtraAddrPlz,
      AddrLabel.digitalAddress => tr.xtraAddrGhDigital,
      AddrLabel.landmark => tr.xtraAddrLandmark,
      AddrLabel.phone => tr.abroadPhone,
      AddrLabel.email => tr.abroadEmail,
    };

String abroadNote(AddrNote n) => switch (n) {
      AddrNote.us => tr.xtraAddrUsNote,
      AddrNote.ca => tr.xtraAddrCaNote,
      AddrNote.ae => tr.xtraAddrAeNote,
      AddrNote.gh => tr.xtraAddrGhNote,
      AddrNote.de => tr.xtraAddrDeNote,
    };

String abroadHint(AddrHint h) => switch (h) {
      AddrHint.usStateZip => tr.xtraAddrHintUs,
      AddrHint.caProvincePostal => tr.xtraAddrHintCa,
      AddrHint.aeNoPostcode => tr.xtraAddrHintAe,
      AddrHint.ghDigital => tr.xtraAddrHintGh,
      AddrHint.deHouseNumberPlz => tr.xtraAddrHintDe,
      AddrHint.postcode => tr.xtraAddrHintPostcode,
      AddrHint.noPostcode => tr.xtraAddrHintNoPostcode,
    };

/// "Which country is it going to?": a search, each country with how its addresses are written, and why a country
/// may be missing. Returns the chosen country's code.
class AbroadCountryScreen extends StatefulWidget {
  const AbroadCountryScreen({super.key, this.selected});
  final String? selected;
  @override
  State<AbroadCountryScreen> createState() => _AbroadCountryScreenState();
}

class _AbroadCountryScreenState extends State<AbroadCountryScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final found = searchAbroadCountries(_query.text);
    return FlowPage(
      title: tr.xtraAddrYourAddressAbroad,
      children: [
        FlowHeading(tr.xtraAddrWhichCountry, sub: tr.xtraAddrWhichCountrySub),
        TextField(
          key: const ValueKey('abroad-country-search'),
          controller: _query,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(hintText: tr.xtraAddrSearchCountries, prefixIcon: const Icon(Icons.search)),
        ),
        const SizedBox(height: 12),
        for (final f in found) ...[
          KitOptionTile(
            key: ValueKey('country-${f.code}'),
            icon: PhosphorIconsDuotone.globeHemisphereWest,
            title: f.name,
            subtitle: abroadHint(f.hint),
            selected: f.code == widget.selected,
            onTap: () => Navigator.of(context).pop(f.code),
          ),
          const SizedBox(height: 8),
        ],
        if (found.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(tr.xtraAddrNoMatch, style: TextStyle(color: AppColors.grey700))),
        const SizedBox(height: 6),
        KitNote(text: tr.xtraAddrCantFind, icon: PhosphorIconsDuotone.info),
      ],
    );
  }
}
