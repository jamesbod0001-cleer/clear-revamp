import 'package:intl/intl.dart';

final _whole = NumberFormat('#,##0', 'en_NG');
final _kobo = NumberFormat('#,##0.00', 'en_NG');

/// One way to show naira everywhere: ₦3,762.50 when there are kobo, ₦3,762 when there are none. Never rounds kobo
/// away, so the header, the Pay button and the refund all show the same figure.
String naira(num value) {
  final kobo = (value * 100).round();
  return '₦${kobo % 100 == 0 ? _whole.format(kobo ~/ 100) : _kobo.format(kobo / 100)}';
}
