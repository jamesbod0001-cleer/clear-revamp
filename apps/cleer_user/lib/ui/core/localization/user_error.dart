import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// What a customer sees when something fails: a plain sentence and a support code. The raw error, which can
/// name fields, services and internals, never reaches the screen; it goes to Sentry under the same code.
///
///   CLR-100 network · CLR-200 permission · CLR-300 not found · CLR-400 rejected details
///   CLR-500 server · CLR-510 timeout     The suffix identifies the specific error for support.
final _technical = RegExp(
  r'graphql|exception|unauthori[sz]ed|not authorized|errortype|stack|lambda|dynamo|appsync|cognito|http|arn:|null|undefined|typeerror|[{}\[\]<>]|\w+\.\w+\(',
  caseSensitive: false,
);

/// A bare server code such as SELLER_NO_PAYOUT: a rule that was written without a sentence for the customer.
final _bareCode = RegExp(r'^[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+$|^[A-Z]{4,}$');

/// Server rules send messages written for customers, so those are shown as they are. A bare code is not one.
bool isCustomerSafe(String message) => message.length <= 200 && !_technical.hasMatch(message) && !_bareCode.hasMatch(message.trim());

/// Plain sentences for the bare codes a customer can run into. Anything not listed gets the general
/// sentence for its kind plus a support code, never the code itself.
const _codeText = <String, String>{
  'SELLER_NO_PAYOUT': 'This seller can’t take orders yet: they haven’t added a payout bank. Try again later or message them.',
  'OWN_LISTING': 'This is your own listing, so you can’t buy it.',
  'INVALID_QUANTITY': 'Choose how many you want, then try again.',
  'INVALID_LISTING': 'This item is no longer available.',
  'NOT_AVAILABLE': 'This is no longer available.',
  'NOT_ACTIVE': 'This is no longer active.',
  'CLOSED': 'This is closed, so it can’t be changed.',
  'CHECKOUT_UNAVAILABLE': 'Checkout isn’t available right now. Please try again shortly.',
  'PAYMENTS_UNAVAILABLE': 'Payment setup is being completed. Please try again shortly.',
  'UNAVAILABLE': 'This isn’t available right now. Please try again shortly.',
  'LINK_UNAVAILABLE': 'This link isn’t available.',
  'LINK_EXPIRED': 'This link has expired. Ask the sender for a new one.',
  'LINK_ALREADY_USED': 'This link has already been used.',
  'INVALID_LINK': 'This link isn’t valid. Check it and try again.',
  'LINK_FAILED': 'We couldn’t create the link. Please try again.',
  'RIDER_LINK_UNAVAILABLE': 'The rider’s link isn’t available right now. Please try again.',
  'TRY_AGAIN': 'Please try again.',
  'CHANGED': 'This changed while you were looking at it. Refresh and try again.',
  'TOO_LATE': 'It’s too late to change this.',
  'TOO_MANY_ATTEMPTS': 'Too many attempts. Please wait a while and try again.',
  'TOO_MANY_FILES': 'That’s too many files. Remove some and try again.',
  'ACCOUNT_RESTRICTED': 'Your account is restricted. Chat with support to restore access.',
  'SELF_PAYMENT': 'You can’t pay yourself.',
  'SELF_CHANGE': 'You can’t make this change to your own account.',
  'UNSUPPORTED_CURRENCY': 'This is only available for naira transactions.',
  'SHIPMENT_EXISTS': 'A delivery is already arranged for this transaction.',
  'NO_SHIPMENT': 'No delivery has been arranged for this transaction yet.',
  'NOT_MEETUP': 'This transaction isn’t set up as an in-person meetup.',
  'CODE_REQUIRED': 'Enter the handover code to continue.',
  'RIDER_FEE_UNPAID': 'The rider’s fee hasn’t been paid yet.',
  'RIDER_VERIFICATION_REQUIRED': 'The rider needs to verify their ID and payout bank first.',
  'FEE_ACCEPTANCE_REQUIRED': 'Accept the delivery fee (minimum ₦100) to continue.',
  'FEE_LOCKED': 'The delivery fee can no longer be changed.',
  'NOT_DISPUTABLE': 'A problem can’t be reported on this transaction at this stage.',
  'MUST_DISPUTE': 'Report a problem on this transaction instead.',
  'ALREADY_OPEN': 'There is already an open case for this.',
  'NOT_OPEN': 'This case is no longer open.',
  'NOT_PENDING': 'This is no longer waiting for a decision.',
  'MILESTONE_REQUIRED': 'Choose a milestone first.',
  'NOTE_REQUIRED': 'Add a short note to continue.',
  'MISSING_FIELDS': 'Some details are missing. Fill them in and try again.',
  'EMPTY': 'Add something first, then try again.',
  'INVALID_STARS': 'Choose a rating from 1 to 5 stars.',
  'INVALID_QUESTION': 'Rewrite your question without phone numbers or links, then try again.',
  'INVALID_PHONE': 'Enter a valid phone number.',
  'INVALID_BANK': 'Choose a valid bank.',
  'INVALID_BANK_ACCOUNT': 'Check the account number and bank, then try again.',
  'INVALID_ACCOUNT': 'Check the account details and try again.',
  'INVALID_LOCATION': 'We couldn’t read that location. Try again.',
  'BANK_SAVE_FAILED': 'We couldn’t save your bank account. Please try again.',
  'HANDLE_TAKEN': 'That shop link is taken. Try another.',
  'EXISTS': 'This already exists.',
  'IDENTITY_IN_USE': 'This ID is already linked to another Cleer account. Chat with support if that’s wrong.',
  'IDENTITY_UNAVAILABLE': 'ID checks aren’t available right now. Please try again shortly.',
  'IDENTITY_LINK_REQUIRED': 'Verify your ID to continue.',
  'SIGNUP_SESSION_EXPIRED': 'Your sign-up took too long. Please start again.',
  'SIGNUP_REQUEST_IN_PROGRESS': 'We’re still working on your last request. Give it a moment.',
  'SIGNUP_ATTEMPTS_EXCEEDED': 'Too many attempts. Please wait a while and try again.',
  'SIGNUP_RESEND_COOLDOWN': 'Please wait a little before asking for another code.',
  'SIGNUP_CONTACT_INVALID': 'Check your phone number or email and try again.',
  'SIGNUP_CONTACT_CHANGED': 'Your contact details changed. Please start again.',
  'SECURITY_UNAVAILABLE': 'We couldn’t complete a security check. Please try again shortly.',
  'RISK_UNAVAILABLE': 'We couldn’t complete a safety check. Please try again shortly.',
  'AI_UNAVAILABLE': 'Ava isn’t available right now. Please try again shortly.',
  'QUOTES_UNAVAILABLE': 'Courier prices aren’t available right now. Please try again shortly.',
};

(int, String) _classify(Object e, String raw) {
  final s = raw.toLowerCase().replaceAll('_', ' ');
  if (e is UnauthorizedException || s.contains('unauthorized') || s.contains('not authorized') || s.contains('forbidden') || s.contains('not allowed')) return (200, tr.errPermission);
  if (e is NotFound || s.contains('not found')) return (300, tr.errNotFound);
  if (s.contains('timeout') || s.contains('timed out')) return (510, tr.errTimeout);
  if (s.contains('network') || s.contains('socket') || s.contains('connection') || s.contains('failed to fetch')) return (100, tr.errNetwork);
  if (s.contains('validation') || s.contains('invalid') || s.contains('variable')) return (400, tr.errInvalid);
  return (500, tr.errServer);
}

/// Short, stable and one-way, so the same fault gives the same code without revealing anything.
String _suffix(String raw) {
  var h = 0x811c9dc5;
  for (final c in raw.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return (h & 0xfffff).toRadixString(36).toUpperCase().padLeft(4, '0');
}

String userErrorText(Object e, {String? message}) {
  if (message != null && message.isNotEmpty && isCustomerSafe(message)) return message;
  // A rule that failed with only its code: use its sentence when there is one.
  final bare = (message ?? '').trim();
  if (_bareCode.hasMatch(bare) && _codeText.containsKey(bare)) return _codeText[bare]!;
  final raw = message ?? e.toString();
  final (group, text) = _classify(e, raw);
  final code = 'CLR-$group-${_suffix(raw)}';
  Sentry.captureMessage('$code $raw').ignore();
  return tr.errWithCode(text, code);
}
