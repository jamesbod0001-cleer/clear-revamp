import 'package:sentry_flutter/sentry_flutter.dart';

/// What Sentry may carry about a page, and nothing personal.
///
/// go_router hands every page its path and query values as route arguments, and Sentry's navigator observer copies
/// those into navigation breadcrumbs (sent with every error) and into screen-load transactions. Some of them are
/// personal or secret: a phone number (`/create_password?phoneNumber=`), the other person's name
/// (`/agreements/:id/receipt?counterparty=`), one-time tokens (`/t/:token`, `/w/pin/:token`) and a guest's order key
/// (`/o/:code?k=`). On the web, Sentry also records the page address itself. These callbacks keep the page names
/// (route patterns like `details/:id`) and drop the values.

/// Pages whose address is itself a secret (it opens a deal, an order or a sign-in step): everything after the prefix
/// is hidden. Shop (/s/, /p/) and referral (/r/) addresses are public and stay.
const _secretPrefixes = ['/t/', '/w/', '/o/', '/door/', '/a/', '/pod/'];

/// Ten or more digits in a row (spaces or dashes allowed): phone and account numbers.
final _longNumber = RegExp(r'\+?\d(?:[\s-]?\d){9,}');
final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+');

/// [path] with the secret part of a secret page hidden.
String scrubPath(String path) {
  for (final prefix in _secretPrefixes) {
    if (path.startsWith(prefix) && path.length > prefix.length) return '${prefix}hidden';
  }
  return path;
}

/// [text] with phone numbers, account numbers and email addresses hidden.
String scrubText(String text) => text.replaceAll(_email, '[email]').replaceAll(_longNumber, '[number]');

void _scrubRequest(SentryRequest? request) {
  if (request == null) return;
  final url = request.url;
  if (url != null) {
    final uri = Uri.tryParse(url);
    request.url = uri == null
        ? null
        : (uri.hasScheme ? Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null, path: scrubPath(uri.path)) : Uri(path: scrubPath(uri.path))).toString();
  }
  request.queryString = null;
  request.fragment = null;
}

void _scrubEvent(SentryEvent event) {
  _scrubRequest(event.request);
  final name = event.transaction;
  if (name != null && name.startsWith('/')) event.transaction = scrubPath(name);
  final message = event.message;
  if (message != null) message.formatted = scrubText(message.formatted);
  for (final e in event.exceptions ?? const <SentryException>[]) {
    final value = e.value;
    if (value != null) e.value = scrubText(value);
  }
}

/// Errors: the page address without its query or secret part, and no phone numbers or emails in the text.
SentryEvent? scrubSentryEvent(SentryEvent event, Hint hint) {
  _scrubEvent(event);
  return event;
}

/// Screen-load transactions: no route arguments.
SentryTransaction? scrubSentryTransaction(SentryTransaction transaction, Hint hint) {
  _scrubEvent(transaction);
  // ignore: deprecated_member_use
  final extra = transaction.extra;
  // ignore: deprecated_member_use
  if (extra != null && extra.containsKey(_routeArguments)) transaction.extra = {...extra}..remove(_routeArguments);
  final trace = transaction.contexts.trace;
  final data = trace?.data;
  if (trace != null && data != null && data.containsKey(_routeArguments)) trace.data = {...data}..remove(_routeArguments);
  return transaction;
}

const _routeArguments = 'route_settings_arguments';

/// Breadcrumbs: navigation ones keep the page names and lose the route arguments; messages lose numbers and emails.
Breadcrumb? scrubSentryBreadcrumb(Breadcrumb? crumb, Hint hint) {
  if (crumb == null) return null;
  final data = crumb.data;
  if (data != null && (data.containsKey('from_arguments') || data.containsKey('to_arguments'))) {
    crumb.data = {...data}
      ..remove('from_arguments')
      ..remove('to_arguments');
  }
  final message = crumb.message;
  if (message != null) crumb.message = scrubText(message);
  return crumb;
}

/// The privacy callbacks, set on the options Sentry starts with.
void applySentryPrivacy(SentryFlutterOptions options) {
  options
    ..beforeSend = scrubSentryEvent
    ..beforeSendTransaction = scrubSentryTransaction
    ..beforeBreadcrumb = scrubSentryBreadcrumb;
}
