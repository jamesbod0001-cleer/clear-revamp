import 'package:cleer_core/config/pay_code_guard.dart'
    show normalizePayCode, validPayCode;

/// Why the in-app camera can't scan: the person said no to the camera, or this device has none (or it failed).
enum QrCameraProblem { denied, unavailable }

/// Where a storefront QR says it was printed; anything else is dropped.
const _storefrontFrom = {'badge', 'sticker', 'poster'};

/// One path part of a Cleer address: a handle, slug or short code. Nothing that could change the path.
final _part = RegExp(r'^(?=.*[A-Za-z0-9])[A-Za-z0-9._~-]{1,80}$');

/// What a buyer may type or a QR may hold as a bare pay code (HEAD45, head-45, "HEAD 45").
final _bareCode = RegExp(r'^[A-Za-z0-9 -]{4,12}$');

/// The in-app place a scanned or pasted text opens, or null when it isn't a Cleer code.
///
/// Only `https` addresses on [hosts] (the app's public host and its own base host) count, plus a bare pay code.
/// Every other address, including other sites, `http`, other schemes and unknown Cleer paths, gives null so the
/// scanner never opens anything outside the app.
String? qrScanTarget(String raw, {required Iterable<String> hosts}) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  if (_bareCode.hasMatch(text)) {
    final code = normalizePayCode(text);
    return validPayCode(code) ? _loc('/pay', {'code': code}) : null;
  }

  final uri = Uri.tryParse(text);
  if (uri == null ||
      uri.scheme.toLowerCase() != 'https' ||
      uri.userInfo.isNotEmpty)
    return null;
  if (uri.hasPort && uri.port != 443) return null;
  final allowed = {for (final h in hosts) h.toLowerCase()};
  if (!allowed.contains(uri.host.toLowerCase())) return null;

  final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty || parts.skip(1).any((p) => !_part.hasMatch(p)))
    return null;
  final q = uri.queryParameters;
  return switch (parts) {
    ['p', final handle, final slug] => _loc('/p/$handle/$slug', {'c': 'qr'}),
    ['s', final handle] => _loc('/s/$handle', {
      if (_storefrontFrom.contains(q['from'])) 'from': q['from']!,
    }),
    ['pod', final code] => '/pod/$code',
    ['a', final code] => '/a/$code',
    // Pay on delivery by QR: the deal's own pay link, shown by the seller or their rider at the door.
    ['agreements', 'details', final id] when q['action'] == 'pay' => _loc('/agreements/details/$id', {'action': 'pay'}),
    ['door', final code, final token] => '/door/$code/$token',
    ['pay'] => _payLocation(q['code']),
    _ => null,
  };
}

String _payLocation(String? code) {
  final c = normalizePayCode(code ?? '');
  return validPayCode(c) ? _loc('/pay', {'code': c}) : '/pay';
}

String _loc(String path, Map<String, String> query) =>
    Uri(path: path, queryParameters: query.isEmpty ? null : query).toString();
