/// What Find a product fills in when the buyer taps "They have it, set up payment" on a shop from Google.
class CreateAgreementPrefill {
  const CreateAgreementPrefill({this.item, this.phone, this.requestId, this.shopKey, this.againOf, this.againName});

  /// Home's "Pay again": the buyer's finished deal with this seller. The server locks the new link to that seller's
  /// number (shared/pay-again.ts); the app never has it. [againName] is the seller's name as Home showed it.
  final String? againOf;
  final String? againName;

  /// The product the buyer asked the shop about, in their own words.
  final String? item;

  /// The shop's public number from Google (+234…).
  final String? phone;

  /// The buyer's request and the shop in it, so the deal is linked back for its reminders.
  final String? requestId;
  final String? shopKey;

  static final _phone = RegExp(r'^\+234\d{10}$');

  /// Only values that are safe to put in the form: a shared link could carry anything.
  String? get cleanItem {
    final t = item?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    return t.length < 2 ? null : (t.length > 100 ? t.substring(0, 100) : t);
  }

  String? get cleanPhone => phone != null && _phone.hasMatch(phone!) ? phone : null;
}
