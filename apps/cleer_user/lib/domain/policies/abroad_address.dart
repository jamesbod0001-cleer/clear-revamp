/// How an address is written in each country a parcel can be shipped to, in one place.
///
/// The form for an address abroad is drawn from [abroadFormatFor]: which boxes it has, in what order, what each is
/// called there, which are optional, the list a region is picked from, and how the postcode is checked. The server
/// checks the same rules (amplify/functions/shared/abroad-address.ts) and takes the address in one shape whatever the
/// country (see [composeAbroadPlace]).
library;

/// The boxes an address abroad can have.
enum AddrField { name, street, unit, houseNumber, building, flat, area, region, city, postcode, digitalAddress, landmark, phone, email }

/// What a box is called. The app turns each into words in the chosen language.
enum AddrLabel {
  receiverName,
  street,
  streetOptional,
  streetAndHouse,
  aptSuiteUnit,
  unitOrApartment,
  addressLine2,
  houseNumber,
  buildingOrVilla,
  flatOrOffice,
  areaOrCommunity,
  state,
  province,
  emirate,
  region,
  city,
  townOrCity,
  postcode,
  zipCode,
  postalCode,
  plz,
  digitalAddress,
  landmark,
  phone,
  email,
}

/// The short line under a country's name in the country list.
enum AddrHint { usStateZip, caProvincePostal, aeNoPostcode, ghDigital, deHouseNumberPlz, postcode, noPostcode }

/// The note under a country's form that explains its format.
enum AddrNote { us, ca, ae, gh, de }

/// The format help under the postcode box.
enum PostcodeHelp { fiveDigits, canadian }

class AddrFieldSpec {
  const AddrFieldSpec(this.field, this.label, {this.optional = false});
  final AddrField field;
  final AddrLabel label;
  final bool optional;
}

class AbroadFormat {
  const AbroadFormat({
    required this.code,
    required this.name,
    required this.fields,
    required this.hint,
    this.regions = const [],
    this.note,
    this.postcodeHelp,
  });

  /// ISO 3166 code, as the server takes it.
  final String code;

  /// The country's name in English, as couriers write it.
  final String name;
  final List<AddrFieldSpec> fields;
  final AddrHint hint;

  /// Where the region is picked from a list (US states, Canadian provinces, emirates, Ghana's regions).
  final List<String> regions;
  final AddrNote? note;
  final PostcodeHelp? postcodeHelp;

  bool has(AddrField f) => fields.any((s) => s.field == f);
  bool optional(AddrField f) => fields.firstWhere((s) => s.field == f, orElse: () => AddrFieldSpec(f, AddrLabel.street, optional: true)).optional;
  bool get usesPostcode => has(AddrField.postcode);
}

const _name = AddrFieldSpec(AddrField.name, AddrLabel.receiverName);
const _phone = AddrFieldSpec(AddrField.phone, AddrLabel.phone);
const _email = AddrFieldSpec(AddrField.email, AddrLabel.email, optional: true);

/// US states and DC, with the first digit their ZIP codes start with (New York also has a few starting 0, El Paso in
/// Texas starts 8). Used to catch a ZIP typed for the wrong state before the carrier refuses it.
const usStateZipStart = <String, String>{
  'Alabama': '3', 'Alaska': '9', 'Arizona': '8', 'Arkansas': '7', 'California': '9', 'Colorado': '8', 'Connecticut': '0',
  'Delaware': '1', 'District of Columbia': '2', 'Florida': '3', 'Georgia': '3', 'Hawaii': '9', 'Idaho': '8', 'Illinois': '6',
  'Indiana': '4', 'Iowa': '5', 'Kansas': '6', 'Kentucky': '4', 'Louisiana': '7', 'Maine': '0', 'Maryland': '2',
  'Massachusetts': '0', 'Michigan': '4', 'Minnesota': '5', 'Mississippi': '3', 'Missouri': '6', 'Montana': '5',
  'Nebraska': '6', 'Nevada': '8', 'New Hampshire': '0', 'New Jersey': '0', 'New Mexico': '8', 'New York': '01',
  'North Carolina': '2', 'North Dakota': '5', 'Ohio': '4', 'Oklahoma': '7', 'Oregon': '9', 'Pennsylvania': '1',
  'Rhode Island': '0', 'South Carolina': '2', 'South Dakota': '5', 'Tennessee': '3', 'Texas': '78', 'Utah': '8',
  'Vermont': '0', 'Virginia': '2', 'Washington': '9', 'West Virginia': '2', 'Wisconsin': '5', 'Wyoming': '8',
};

/// Canadian provinces and territories, with the letters their postal codes start with.
const caProvinceLetters = <String, String>{
  'Alberta': 'T', 'British Columbia': 'V', 'Manitoba': 'R', 'New Brunswick': 'E', 'Newfoundland and Labrador': 'A',
  'Northwest Territories': 'X', 'Nova Scotia': 'B', 'Nunavut': 'X', 'Ontario': 'KLMNP', 'Prince Edward Island': 'C',
  'Quebec': 'GHJ', 'Saskatchewan': 'S', 'Yukon': 'Y',
};

const aeEmirates = ['Abu Dhabi', 'Ajman', 'Dubai', 'Fujairah', 'Ras Al Khaimah', 'Sharjah', 'Umm Al Quwain'];

const ghRegions = [
  'Ahafo', 'Ashanti', 'Bono', 'Bono East', 'Central', 'Eastern', 'Greater Accra', 'North East', 'Northern', 'Oti', 'Savannah',
  'Upper East', 'Upper West', 'Volta', 'Western', 'Western North',
];

final _us = AbroadFormat(
  code: 'US',
  name: 'United States',
  hint: AddrHint.usStateZip,
  note: AddrNote.us,
  postcodeHelp: PostcodeHelp.fiveDigits,
  regions: usStateZipStart.keys.toList(),
  fields: const [
    _name,
    AddrFieldSpec(AddrField.street, AddrLabel.street),
    AddrFieldSpec(AddrField.unit, AddrLabel.aptSuiteUnit, optional: true),
    AddrFieldSpec(AddrField.city, AddrLabel.city),
    AddrFieldSpec(AddrField.region, AddrLabel.state),
    AddrFieldSpec(AddrField.postcode, AddrLabel.zipCode),
    _phone,
    _email,
  ],
);

final _ca = AbroadFormat(
  code: 'CA',
  name: 'Canada',
  hint: AddrHint.caProvincePostal,
  note: AddrNote.ca,
  postcodeHelp: PostcodeHelp.canadian,
  regions: caProvinceLetters.keys.toList(),
  fields: const [
    _name,
    AddrFieldSpec(AddrField.street, AddrLabel.street),
    AddrFieldSpec(AddrField.unit, AddrLabel.unitOrApartment, optional: true),
    AddrFieldSpec(AddrField.city, AddrLabel.city),
    AddrFieldSpec(AddrField.region, AddrLabel.province),
    AddrFieldSpec(AddrField.postcode, AddrLabel.postalCode),
    _phone,
    _email,
  ],
);

const _ae = AbroadFormat(
  code: 'AE',
  name: 'United Arab Emirates',
  hint: AddrHint.aeNoPostcode,
  note: AddrNote.ae,
  regions: aeEmirates,
  fields: [
    _name,
    AddrFieldSpec(AddrField.region, AddrLabel.emirate),
    AddrFieldSpec(AddrField.area, AddrLabel.areaOrCommunity),
    AddrFieldSpec(AddrField.building, AddrLabel.buildingOrVilla),
    AddrFieldSpec(AddrField.flat, AddrLabel.flatOrOffice, optional: true),
    AddrFieldSpec(AddrField.street, AddrLabel.streetOptional, optional: true),
    _phone,
    _email,
  ],
);

const _gh = AbroadFormat(
  code: 'GH',
  name: 'Ghana',
  hint: AddrHint.ghDigital,
  note: AddrNote.gh,
  regions: ghRegions,
  fields: [
    _name,
    AddrFieldSpec(AddrField.region, AddrLabel.region),
    AddrFieldSpec(AddrField.city, AddrLabel.townOrCity),
    AddrFieldSpec(AddrField.digitalAddress, AddrLabel.digitalAddress),
    AddrFieldSpec(AddrField.street, AddrLabel.streetAndHouse, optional: true),
    AddrFieldSpec(AddrField.landmark, AddrLabel.landmark),
    _phone,
    _email,
  ],
);

const _de = AbroadFormat(
  code: 'DE',
  name: 'Germany',
  hint: AddrHint.deHouseNumberPlz,
  note: AddrNote.de,
  postcodeHelp: PostcodeHelp.fiveDigits,
  fields: [
    _name,
    AddrFieldSpec(AddrField.street, AddrLabel.street),
    AddrFieldSpec(AddrField.houseNumber, AddrLabel.houseNumber),
    AddrFieldSpec(AddrField.unit, AddrLabel.addressLine2, optional: true),
    AddrFieldSpec(AddrField.postcode, AddrLabel.plz),
    AddrFieldSpec(AddrField.city, AddrLabel.townOrCity),
    _phone,
    _email,
  ],
);

AbroadFormat _generic(String code, String name, {required bool postcode}) => AbroadFormat(
      code: code,
      name: name,
      hint: postcode ? AddrHint.postcode : AddrHint.noPostcode,
      fields: [
        _name,
        const AddrFieldSpec(AddrField.street, AddrLabel.street),
        const AddrFieldSpec(AddrField.city, AddrLabel.townOrCity),
        if (postcode) const AddrFieldSpec(AddrField.postcode, AddrLabel.postcode),
        _phone,
        _email,
      ],
    );

/// Every country a parcel can be sent to through Cleer: the same list as the server (courier-quote.ts
/// ABROAD_COUNTRIES). The ones with their own way of writing an address come first, as the design lists them.
final List<AbroadFormat> abroadFormats = [
  _generic('GB', 'United Kingdom', postcode: true),
  _us,
  _ca,
  _ae,
  _gh,
  _de,
  for (final (code, name, postcode) in const [
    ('IE', 'Ireland', true), ('FR', 'France', true), ('NL', 'Netherlands', true), ('BE', 'Belgium', true), ('IT', 'Italy', true),
    ('ES', 'Spain', true), ('SE', 'Sweden', true), ('NO', 'Norway', true), ('FI', 'Finland', true), ('DK', 'Denmark', true),
    ('CH', 'Switzerland', true), ('AU', 'Australia', true), ('NZ', 'New Zealand', true), ('QA', 'Qatar', false),
    ('SA', 'Saudi Arabia', true), ('ZA', 'South Africa', true), ('KE', 'Kenya', true), ('CN', 'China', true),
  ])
    _generic(code, name, postcode: postcode),
];

AbroadFormat? abroadFormatFor(String? code) {
  for (final f in abroadFormats) {
    if (f.code == code) return f;
  }
  return null;
}

/// Countries whose name contains [query] (any case), in list order.
List<AbroadFormat> searchAbroadCountries(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return abroadFormats;
  return [for (final f in abroadFormats) if (f.name.toLowerCase().contains(q) || f.code.toLowerCase() == q) f];
}

/// Why a postcode won't do, checked as the carrier would.
enum PostcodeProblem { missing, format, wrongRegion }

/// A postcode as it should be written: upper case, and a Canadian one with its space (A1A 1A1).
String normalisePostcode(String country, String raw) {
  final t = raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
  if (country == 'CA') {
    final compact = t.replaceAll(' ', '');
    return compact.length == 6 ? '${compact.substring(0, 3)} ${compact.substring(3)}' : t;
  }
  return t;
}

/// Null when [postcode] is right for [country] (and for [region] where the two must match). Mirrors postcodeProblem in
/// amplify/functions/shared/abroad-address.ts.
PostcodeProblem? postcodeProblem(String country, String postcode, {String? region}) {
  final p = normalisePostcode(country, postcode);
  if (p.isEmpty) return PostcodeProblem.missing;
  switch (country) {
    case 'US':
      if (!RegExp(r'^\d{5}$').hasMatch(p)) return PostcodeProblem.format;
      final starts = usStateZipStart[region];
      if (starts != null && !starts.contains(p[0])) return PostcodeProblem.wrongRegion;
      return null;
    case 'CA':
      if (!RegExp(r'^[ABCEGHJ-NPRSTVXY]\d[ABCEGHJ-NPRSTV-Z] \d[ABCEGHJ-NPRSTV-Z]\d$').hasMatch(p)) return PostcodeProblem.format;
      final letters = caProvinceLetters[region];
      if (letters != null && !letters.contains(p[0])) return PostcodeProblem.wrongRegion;
      return null;
    case 'DE':
      return RegExp(r'^\d{5}$').hasMatch(p) ? null : PostcodeProblem.format;
    case 'GB':
      return RegExp(r'^[A-Z]{1,2}\d[A-Z\d]? ?\d[A-Z]{2}$').hasMatch(p) ? null : PostcodeProblem.format;
    default:
      return RegExp(r'^[A-Z0-9 -]{2,12}$').hasMatch(p) ? null : PostcodeProblem.format;
  }
}

/// A GhanaPostGPS digital address, like GA-183-8164, written with its dashes; null when it isn't one.
String? ghanaDigitalAddress(String raw) {
  final m = RegExp(r'^([A-Z]{2})-?(\d{3,4}?)-?(\d{3,4})$').firstMatch(raw.trim().toUpperCase().replaceAll(' ', ''));
  return m == null ? null : '${m[1]}-${m[2]}-${m[3]}';
}

/// An international phone number as `+<country code><number>`; null for a Nigerian or malformed one.
String? internationalPhone(String raw) {
  final d = raw.replaceAll(RegExp(r'[^\d+]'), '');
  final e = d.startsWith('00') ? '+${d.substring(2)}' : d;
  return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(e) && !e.startsWith('+234') ? e : null;
}

/// The address in the one shape the server takes for any country (name, address, city, state, postcode, landmark,
/// phone, email), or null while something the country needs is missing or wrong.
Map<String, dynamic>? composeAbroadPlace(AbroadFormat f, Map<AddrField, String> values) {
  String v(AddrField k) => (values[k] ?? '').trim();
  for (final s in f.fields) {
    if (!s.optional && v(s.field).isEmpty) return null;
  }
  if (v(AddrField.name).length < 2) return null;
  final phone = internationalPhone(v(AddrField.phone));
  if (phone == null) return null;
  final email = v(AddrField.email);
  if (email.isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) return null;
  final region = f.has(AddrField.region) ? v(AddrField.region) : null;
  if (region != null && f.regions.isNotEmpty && !f.regions.contains(region)) return null;
  String? postcode;
  if (f.usesPostcode) {
    if (postcodeProblem(f.code, v(AddrField.postcode), region: region) != null) return null;
    postcode = normalisePostcode(f.code, v(AddrField.postcode));
  }
  String? digital;
  if (f.has(AddrField.digitalAddress)) {
    digital = ghanaDigitalAddress(v(AddrField.digitalAddress));
    if (digital == null) return null;
  }
  final lines = switch (f.code) {
    'DE' => ['${v(AddrField.street)} ${v(AddrField.houseNumber)}', v(AddrField.unit)],
    'AE' => [
        if (v(AddrField.flat).isNotEmpty) v(AddrField.flat),
        v(AddrField.building),
        v(AddrField.street),
        v(AddrField.area),
      ],
    'GH' => [v(AddrField.street), digital!],
    _ => [v(AddrField.street), v(AddrField.unit)],
  }.where((l) => l.trim().isNotEmpty).join(', ');
  if (lines.length < 5) return null;
  // The UAE has no town box: the emirate is where the carrier delivers.
  final city = f.has(AddrField.city) ? v(AddrField.city) : (region ?? '');
  if (city.length < 2) return null;
  return {
    'name': v(AddrField.name),
    'address': lines,
    'city': city,
    'country': f.code,
    if (region != null && region.isNotEmpty) 'state': region,
    'postcode': ?postcode,
    if (v(AddrField.landmark).isNotEmpty) 'landmark': v(AddrField.landmark),
    'phone': phone,
    if (email.isNotEmpty) 'email': email,
  };
}
