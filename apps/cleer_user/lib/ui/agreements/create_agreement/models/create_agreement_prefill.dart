/// What Find a product fills in when the buyer taps "They have it, set up payment" on a shop from Google, or Home's
/// "Pay again" when the buyer taps someone they paid before.
class CreateAgreementPrefill {
  const CreateAgreementPrefill({this.item, this.phone, this.requestId, this.shopKey, this.repeatOf, this.repeatName, this.repeatInitials});

  /// Pay again: the finished deal to repeat, and the seller's first name and initials as Home showed them.
  final String? repeatOf;
  final String? repeatName;
  final String? repeatInitials;

  static final _id = RegExp(r'^[a-zA-Z0-9-]{1,64}$');

  /// A deal id, with a short name to show; the server decides whether it may really be repeated.
  ({String id, String name, String initials})? get cleanRepeat {
    final name = repeatName?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    if (repeatOf == null || !_id.hasMatch(repeatOf!) || name.isEmpty) return null;
    final ini = (repeatInitials ?? '').replaceAll(RegExp(r'[^A-Za-z]'), '').toUpperCase();
    return (id: repeatOf!, name: name.length > 40 ? name.substring(0, 40) : name, initials: ini.isEmpty ? name[0].toUpperCase() : ini.substring(0, ini.length > 2 ? 2 : ini.length));
  }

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
