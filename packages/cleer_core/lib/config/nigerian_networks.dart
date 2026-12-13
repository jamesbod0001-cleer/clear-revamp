/// The mobile networks a Nigerian number can be on, and what each one's subscribers text to the regulator's
/// Do Not Disturb shortcode to let every message through again.
///
/// MTN and Airtel use the regulator's own keyword. Glo and T2 (9mobile until August 2025) publish their own.
enum NigerianNetwork {
  mtn('MTN', 'ALLOW'),
  airtel('Airtel', 'ALLOW'),
  glo('Glo', 'CANCEL'),
  t2('T2 (9mobile)', 'START');

  const NigerianNetwork(this.label, this.dndAllowKeyword);

  /// The name people know the network by.
  final String label;

  /// Texted to the Do Not Disturb shortcode to receive all messages.
  final String dndAllowKeyword;
}

/// The number ranges the regulator (NCC) gave each network, by the digits after the leading 0. Longer ranges are
/// listed first because 0702 is split between several small operators and MTN.
///
/// A number keeps its range when its owner moves to another network, so for a ported line this names the network
/// it was first issued on.
const Map<String, NigerianNetwork> _ranges = {
  '7025': NigerianNetwork.mtn,
  '7026': NigerianNetwork.mtn,
  '703': NigerianNetwork.mtn,
  '704': NigerianNetwork.mtn,
  '706': NigerianNetwork.mtn,
  '707': NigerianNetwork.mtn,
  '803': NigerianNetwork.mtn,
  '806': NigerianNetwork.mtn,
  '810': NigerianNetwork.mtn,
  '813': NigerianNetwork.mtn,
  '814': NigerianNetwork.mtn,
  '816': NigerianNetwork.mtn,
  '903': NigerianNetwork.mtn,
  '906': NigerianNetwork.mtn,
  '913': NigerianNetwork.mtn,
  '916': NigerianNetwork.mtn,
  '701': NigerianNetwork.airtel,
  '708': NigerianNetwork.airtel,
  '802': NigerianNetwork.airtel,
  '808': NigerianNetwork.airtel,
  '812': NigerianNetwork.airtel,
  '901': NigerianNetwork.airtel,
  '902': NigerianNetwork.airtel,
  '904': NigerianNetwork.airtel,
  '907': NigerianNetwork.airtel,
  '911': NigerianNetwork.airtel,
  '912': NigerianNetwork.airtel,
  '705': NigerianNetwork.glo,
  '805': NigerianNetwork.glo,
  '807': NigerianNetwork.glo,
  '811': NigerianNetwork.glo,
  '815': NigerianNetwork.glo,
  '905': NigerianNetwork.glo,
  '915': NigerianNetwork.glo,
  '809': NigerianNetwork.t2,
  '817': NigerianNetwork.t2,
  '818': NigerianNetwork.t2,
  '908': NigerianNetwork.t2,
  '909': NigerianNetwork.t2,
};

/// A Nigerian mobile number, read from the international form the app keeps (+2348031234567).
class NigerianMobile {
  const NigerianMobile._(this.national, this.network);

  /// The number as it is dialled inside Nigeria: 08031234567.
  final String national;

  /// The network the number's range belongs to, or null for a range this app does not know.
  final NigerianNetwork? network;

  static final _pattern = RegExp(r'^\+234([789][01]\d{8})$');

  /// Null for anything that is not a Nigerian mobile number in international form.
  static NigerianMobile? tryParse(String? e164) {
    final match = _pattern.firstMatch(e164?.trim() ?? '');
    if (match == null) return null;
    final digits = match.group(1)!;
    return NigerianMobile._('0$digits', _ranges[digits.substring(0, 4)] ?? _ranges[digits.substring(0, 3)]);
  }

  /// The number with its middle hidden: 0803 ••• 4567.
  String get masked => '${national.substring(0, 4)} ••• ${national.substring(7)}';
}
