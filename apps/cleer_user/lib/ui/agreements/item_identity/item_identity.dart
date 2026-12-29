import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show amplifyAPIProvider, sendClientWriteForResult;
import 'package:cleer_core/cleer_core.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A phone's IMEI or a car's VIN on a deal. The seller records it before payment; the buyer checks it at handover.
/// Nothing is looked up: it is a record for the handover and for a dispute. The server keeps the same rules
/// (amplify/functions/shared/item-identity.ts) and enforces who may write it and when.
enum ItemIdentityKind {
  imei('IMEI'),
  vin('VIN');

  const ItemIdentityKind(this.code);
  final String code;

  static ItemIdentityKind? fromCode(Object? code) => switch (code) { 'IMEI' => imei, 'VIN' => vin, _ => null };
}

final _accessory = RegExp(r'\b(charger|case|cover|protector|holder|cable|mount|pouch|stand|tyres?|tires?|rims?|battery|spare|parts?|seat ?covers?|toy)\b', caseSensitive: false);
final _phone = RegExp(r'\b(phones?|iphones?|smartphones?|samsung|galaxy|pixel|tecno|infinix|itel|redmi|xiaomi|oppo|vivo|nokia|huawei|ipads?|tablets?)\b', caseSensitive: false);
final _car = RegExp(r'\b(cars?|vehicles?|toyota|honda|lexus|camry|corolla|highlander|sienna|venza|rav4|mercedes|benz|bmw|audi|hyundai|kia|nissan|ford|peugeot|volkswagen|jeep|suv|acura|mazda|mitsubishi|range ?rover)\b', caseSensitive: false);

/// Whether a deal is for a phone or tablet (IMEI) or a car (VIN), from its category and what the item is called.
/// Accessories ("iPhone charger", "car seat cover") and anything else get null: no field is shown.
ItemIdentityKind? itemIdentityKindFor({required AgreementCategory? category, required String description}) {
  if (category != AgreementCategory.physicalGoods) return null;
  final item = description.split(',').first;
  if (_accessory.hasMatch(item)) return null;
  if (_car.hasMatch(item)) return ItemIdentityKind.vin;
  if (_phone.hasMatch(item)) return ItemIdentityKind.imei;
  return null;
}

/// The Luhn check every IMEI's last digit carries.
bool luhnValid(String digits) {
  if (!RegExp(r'^\d+$').hasMatch(digits)) return false;
  var sum = 0;
  for (var i = 0; i < digits.length; i++) {
    var d = int.parse(digits[digits.length - 1 - i]);
    if (i.isOdd) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
  }
  return sum % 10 == 0;
}

/// 15 digits with a good check digit, spaces and dashes ignored; null when it can't be an IMEI.
String? cleanImei(String raw) {
  final s = raw.replaceAll(RegExp(r'[\s-]'), '');
  return RegExp(r'^\d{15}$').hasMatch(s) && luhnValid(s) ? s : null;
}

/// 17 letters and digits, never I, O or Q, in capitals; spaces and dashes ignored; null when it can't be a VIN.
String? cleanVin(String raw) {
  final s = raw.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
  return RegExp(r'^[A-HJ-NPR-Z0-9]{17}$').hasMatch(s) ? s : null;
}

String? cleanIdentity(ItemIdentityKind kind, String raw) => kind == ItemIdentityKind.imei ? cleanImei(raw) : cleanVin(raw);

/// The plain message for a number typed wrong; null when it is empty (optional) or good.
String? itemIdentityError(ItemIdentityKind kind, String raw) {
  if (raw.trim().isEmpty || cleanIdentity(kind, raw) != null) return null;
  return kind == ItemIdentityKind.imei ? tr.itemIdImeiError : tr.itemIdVinError;
}

/// The number recorded on a deal.
class ItemIdentityInfo {
  const ItemIdentityInfo({required this.kind, required this.value, this.value2, this.buyerCheck});
  final ItemIdentityKind kind;
  final String value;
  final String? value2;

  /// MATCHES | MISMATCH once the buyer has checked it.
  final String? buyerCheck;

  bool get checked => buyerCheck != null;
  bool get matches => buyerCheck == 'MATCHES';
}

/// What this person sees for the deal: the number (null when none was added), and what they may do with it.
class ItemIdentityView {
  const ItemIdentityView({this.identity, this.canEdit = false, this.canAnswer = false});
  final ItemIdentityInfo? identity;
  final bool canEdit;
  final bool canAnswer;

  static const none = ItemIdentityView();

  factory ItemIdentityView.fromJson(Map<String, dynamic> j) {
    final id = j['identity'] is Map ? Map<String, dynamic>.from(j['identity'] as Map) : null;
    final kind = ItemIdentityKind.fromCode(id?['kind']);
    return ItemIdentityView(
      identity: id == null || kind == null || id['value'] is! String
          ? null
          : ItemIdentityInfo(kind: kind, value: id['value'] as String, value2: id['value2'] as String?, buyerCheck: id['buyerCheck'] as String?),
      canEdit: j['canEdit'] == true,
      canAnswer: j['canAnswer'] == true,
    );
  }
}

/// Sends one of the server's itemIdentity actions (clientWrite). A provider so tests can stand in for the server.
final itemIdentityCallProvider = Provider<ItemIdentityCall>(
  (ref) => (action, input) => sendClientWriteForResult(ref.read(amplifyAPIProvider), action, input),
);

/// The IMEI or VIN on a deal, as this person may see it.
final itemIdentityProvider = FutureProvider.autoDispose.family<ItemIdentityView, String>((ref, agreementId) async {
  rereadOnChange(ref, agreementId: agreementId);
  if (ref.watch(guestModeProvider)) return ItemIdentityView.none;
  return ItemIdentityView.fromJson(await ref.read(itemIdentityCallProvider)('itemIdentity', {'agreementId': agreementId}));
});

typedef ItemIdentityCall = Future<Map<String, dynamic>> Function(String action, Map<String, dynamic> input);

/// The seller saves (or with an empty value, removes) the number on an unpaid deal.
Future<ItemIdentityView> sendItemIdentity(ItemIdentityCall call, String agreementId, ItemIdentityKind kind, String value, [String value2 = '']) async =>
    ItemIdentityView.fromJson(await call('setItemIdentity',
        {'agreementId': agreementId, 'kind': kind.code, 'value': value.trim(), if (value2.trim().isNotEmpty) 'value2': value2.trim()}));

Future<ItemIdentityView> saveItemIdentity(WidgetRef ref, String agreementId, ItemIdentityKind kind, String value, [String value2 = '']) async {
  final out = await sendItemIdentity(ref.read(itemIdentityCallProvider), agreementId, kind, value, value2);
  ref.invalidate(itemIdentityProvider(agreementId));
  return out;
}

/// The buyer's check at handover.
Future<ItemIdentityView> answerItemIdentity(WidgetRef ref, String agreementId, {required bool matches}) async {
  final out = ItemIdentityView.fromJson(await ref.read(itemIdentityCallProvider)('answerItemIdentity', {'agreementId': agreementId, 'matches': matches}));
  ref.invalidate(itemIdentityProvider(agreementId));
  return out;
}

/// The dispute reason a "Doesn't match" opens with. The server takes it like any other reason and holds the money.
const identityMismatchReason = 'identity_mismatch';

/// "The seller says this phone's IMEI is …" for the invited buyer's deal preview; null when none was recorded.
String? previewIdentityLine(AgreementPreview p) {
  final kind = ItemIdentityKind.fromCode(p.itemIdKind);
  final v = p.itemIdValue, v2 = p.itemIdValue2;
  if (kind == null || v == null || v.isEmpty) return null;
  if (kind == ItemIdentityKind.vin) return tr.itemIdBuyerVin(v);
  return v2 == null || v2.isEmpty ? tr.itemIdBuyerImei(v) : tr.itemIdBuyerImeiTwo(v, v2);
}
