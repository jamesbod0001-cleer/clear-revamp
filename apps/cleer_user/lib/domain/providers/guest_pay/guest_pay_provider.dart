import 'package:cleer/domain/providers/v5/v5_providers.dart' show runPublic;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Pay without an account (PayBtn-5/6/7). Server: shared/guest-session.ts, guest-identity.ts, guest-deal.ts,
/// guest-track.ts. Off until CleerRules.guestPayOn. The session lives in memory only, never on the phone's storage,
/// and lasts two hours on the server.
class GuestPayApi {
  GuestPayApi(this._run);
  final Future<dynamic> Function(String kind, Map<String, dynamic> params) _run;

  /// Texts the 6-digit code. Returns the masked number ("0803 ••• 4567").
  Future<String> sendCode(String phone) async => '${((await _run('guestCodeStart', {'phone': phone})) as Map)['sentTo']}';

  /// The texted code: a session that can't pay yet.
  Future<String> checkCode(String phone, String code) async => '${((await _run('guestCodeCheck', {'phone': phone, 'code': code})) as Map)['session']}';

  /// The BVN check (CBN Tier 1): a session that can pay, and the first name on the BVN.
  Future<({String session, String firstName, String number})> confirmBvn(String session, String bvn) async {
    final j = (await _run('guestIdCheck', {'session': session, 'bvn': bvn})) as Map;
    return (session: '${j['session']}', firstName: '${j['firstName'] ?? ''}', number: '${j['number'] ?? ''}');
  }

  /// Rider prices to the guest's address for this link: the courier, how long and the price, each with a token only
  /// this guest can commit.
  Future<List<GuestRider>> quote(String session, {required String linkId, required Map<String, dynamic> address}) async {
    final j = (await _run('guestQuote', {'session': session, 'linkId': linkId, 'dropoff': address})) as Map;
    return [
      for (final q in (j['quotes'] as List? ?? const []))
        (name: '${(q as Map)['providerName'] ?? q['provider'] ?? ''}', etaHours: (q['etaHours'] as num?)?.toInt(), price: (q['price'] as num).toDouble(), token: '${q['quoteToken']}'),
    ];
  }

  /// [quoteToken] null: the guest collects it.
  Future<({String id, String shortCode, double total})> createDeal(String session, {required String linkId, required Map<String, dynamic> address, required String channel, String? quoteToken, String? requestId, double? expectedAmount}) async {
    final j = (await _run('guestCreateDeal', {'session': session, 'linkId': linkId, 'address': address, 'channel': channel, if (requestId != null) 'requestId': requestId, if (expectedAmount != null) 'expectedAmount': expectedAmount,
      if (quoteToken == null) 'delivery': 'COLLECT' else 'quoteToken': quoteToken})) as Map;
    return (id: '${j['id']}', shortCode: '${j['shortCode']}', total: (j['total'] as num).toDouble());
  }

  /// Flutterwave's page for the deal: card, bank transfer, USSD or OPay.
  /// Also the guest's own order page ("Track my order"), the same link their texts carry.
  Future<({String page, String? track})> checkout(String session, {required String agreementId, required String redirectUrl, required double expectedTotal}) async {
    final j = (await _run('guestCheckout', {'session': session, 'agreementId': agreementId, 'redirectUrl': redirectUrl, 'expectedTotal': expectedTotal})) as Map;
    return (page: '${j['link']}', track: j['track'] as String?);
  }

  Future<Map<String, dynamic>> track(String shortCode, String key) async => Map<String, dynamic>.from((await _run('guestTrack', {'shortCode': shortCode, 'key': key})) as Map);

  Future<void> notMe(String shortCode, String key) => _run('guestNotMe', {'shortCode': shortCode, 'key': key});
}

typedef GuestRider = ({String name, int? etaHours, double price, String token});

final guestPayApiProvider = Provider<GuestPayApi>((ref) => GuestPayApi((kind, params) => runPublic(ref.watch(growthRepositoryProvider), kind, params)));

/// A Nigerian number as typed (0803 123 4567, 803…, +234…) in the form the server takes, or null.
String? guestPhone(String raw) {
  final d = raw.replaceAll(RegExp(r'[^0-9+]'), '');
  final m = RegExp(r'^(?:\+?234|0)?([789][01]\d{8})$').firstMatch(d);
  return m == null ? null : '+234${m.group(1)}';
}
