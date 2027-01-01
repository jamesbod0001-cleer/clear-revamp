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
bool isCustomerSafe(String message) => message.length <= 280 && !_technical.hasMatch(message) && !_bareCode.hasMatch(message.trim());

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
  'UPDATE_REQUIRED': 'Update the app to the latest version to continue.',
  'LOCKED_FIELD': 'This detail is locked and can’t be changed here. Chat with support if it’s wrong.',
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
  'CODE_REQUIRED': 'Enter the delivery code to continue.',
  'RIDER_FEE_UNPAID': 'The rider’s fee hasn’t been paid yet.',
  'RIDER_VERIFICATION_REQUIRED': 'The rider needs to verify their ID and payout bank first.',
  'FEE_ACCEPTANCE_REQUIRED': 'Accept the delivery fee (minimum ₦100) to continue.',
  'FEE_LOCKED': 'The delivery fee can no longer be changed.',
  'NOT_DISPUTABLE': 'A problem can’t be reported on this transaction at this stage.',
  'MUST_DISPUTE': 'Report a problem on this transaction instead.',
  'DATE_IN_PAST': 'That date has already passed in Nigeria. Choose today or a later date.',
  'ALREADY_SENT': 'The item has already been sent, so this can’t be cancelled now. Report a problem instead.',
  'USE_DELIVERY_FLOW': 'Use the delivery screen for this step.',
  'SELLER_ACCEPTED_DELIVERY': 'The seller already accepted this deal with courier delivery, so it can’t be removed now.',
  'CHOOSE_DELIVERY': 'Choose how you’ll send it first: a courier price, or deliver it yourself.',
  'DELIVERY_NOT_CHOSEN': 'The seller hasn’t chosen delivery yet. You’ll see the full price before you pay.',
  'DELIVERY_ADDRESS_NEEDED': 'Add where it should be delivered first.',
  'PRICE_CHANGED': 'The total changed since you opened this. Check the new total before paying.',
  'NO_BUYER_ADDRESS': 'The buyer hasn’t added a delivery address yet.',
  'SELLER_PICKS_DELIVERY': 'The seller chooses the courier for this deal. You’ll see the price before you pay.',
  'SELF_NOT_ABROAD': 'For a parcel going abroad, add a DHL, UPS or FedEx price.',
  'EXPORT_CONFIRM': 'Confirm the item is allowed to leave Nigeria.',
  'NOT_ALLOWED_ABROAD': 'Carriers don’t fly this kind of item abroad.',
  'PRICE_TOO_HIGH': 'That price looks too high. Check it, or contact Cleer support.',
  'ABROAD_GOODS_ONLY': 'Shipping abroad is for a one-off sale of physical goods.',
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
  // Rules the server wrote without a sentence. Without an entry here they fall to "Something went wrong" or, for
  // FORBIDDEN and NOT_ALLOWED, to "Log in again", which logging in again cannot fix.
  'FORBIDDEN': 'You can’t do this on this deal. Pull to refresh to see what has changed.',
  'NOT_ALLOWED': 'This can’t be done right now. Pull to refresh to see what has changed.',
  'BUYER_DETAILS_NEEDED': 'Couriers can’t use the buyer’s delivery details. Message the buyer in the chat, send it another way, or ask Cleer support to update them.',
  'LOOKUP_FAILED': 'We couldn’t load this just now. Please try again.',
  'CREATE_FAILED': 'We couldn’t save this. Nothing was charged. Please try again.',
  'UPDATE_FAILED': 'We couldn’t save this change. Please try again.',
  'DELETE_FAILED': 'We couldn’t remove this. Please try again.',
  'STORE_UPDATE_FAILED': 'We couldn’t save your shop details. Please try again.',
  'DEVICE_REGISTRATION_FAILED': 'We couldn’t save this setting. Please try again.',
  'PROFILE_LOOKUP_FAILED': 'We couldn’t finish setting up your account. Check your connection and try again.',
  'PROFILE_CREATE_FAILED': 'We couldn’t finish setting up your account. Check your connection and try again.',
  'CONTACT_IDENTITY_UNAVAILABLE': 'We couldn’t finish setting up your account. Check your connection and try again.',
  'CONTACT_VERIFICATION_REQUIRED': 'Confirm your phone number or email first, then sign in again.',
  'USER_NOT_FOUND': 'We couldn’t load the account for this. If it’s yours, sign out and sign in again.',
  'FEE_CREATE_FAILED': 'We couldn’t set up the rider’s fee. Nothing was charged. Please try again.',
  'FEE_CONFLICT': 'This rider already has a different fee on this delivery. Cancel it first to change the fee.',
  'PAYMENT_ALREADY_BOUND': 'This payment belongs to another deal. Start the payment again.',
  'CUSTOMER_MUST_BE_CALLER': 'We couldn’t set up this payment. Open the deal again and retry. You have not been charged.',
  'INVALID_SELFIE_KEY': 'We couldn’t match your selfie to this account. Sign out, sign in again and retake it.',
  'INVALID_CLAIM': 'Choose a reason and describe the problem.',
  'CHECK_UNAVAILABLE': 'We couldn’t check this just now. Try again in a minute.',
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
    // Multiplied in two halves so the browser (whose numbers lose whole-number accuracy past 2^53) gets the same
    // answer as a phone: the same fault must give the same code everywhere.
    final x = h ^ c;
    h = (((x & 0xffff) * 0x01000193) + ((((x >>> 16) * 0x01000193) & 0xffff) << 16)) & 0xffffffff;
  }
  return (h & 0xfffff).toRadixString(36).toUpperCase().padLeft(4, '0');
}

/// Codes for a payment the server refused before any money moved, so "check if you were debited" advice is wrong.
const _refusedBeforePayment = {
  'LIMIT_EXCEEDED', 'SELLER_LIMIT_REACHED', 'SELLER_UNAVAILABLE', 'NOT_PAYABLE', 'NOT_ACCEPTED', 'PAY_EXPIRED',
  'DELIVERY_ADDRESS_NEEDED', 'DELIVERY_NOT_CHOSEN', 'OUT_OF_STOCK', 'LISTING_UNAVAILABLE', 'ACCOUNT_RESTRICTED',
};
bool refusedBeforePayment(Object e) => e is UnknownDataFailure && _refusedBeforePayment.contains(e.code);

/// Why the bank or payment provider turned a payment down, when it told us.
String? _paymentText(Object e) => switch (e) {
  InsufficientFunds() => tr.payInsufficientFunds,
  TransactionLimitExceeded() => tr.payLimitExceeded,
  PaymentDeclined() => tr.payDeclined,
  VerificationFailed() => tr.payVerificationFailed,
  InvalidCard() => tr.payInvalidCard,
  _ => null,
};

/// A refusal that arrived whole as "CODE|Sentence": the customer gets the sentence, or the bare code when the
/// rule was written without one, so the code's own sentence can be looked up.
final _coded = RegExp(r'^([A-Z][A-Z0-9_]*)\|(.*)$', dotAll: true);
String? _withoutCode(String? text) {
  final match = text == null ? null : _coded.firstMatch(text.trim());
  if (match == null) return text;
  final sentence = match.group(2)!.trim();
  return sentence.isEmpty ? match.group(1) : sentence;
}

/// The sentence for a sign-in service refusal that needs no screen-specific wording. Null for anything else, which
/// then gets the general sentence and a support code.
String? _authText(AuthFailure failure) => switch (failure) {
  InvalidPasswordException() => tr.invalidPasswordExceptionMessage,
  InvalidParameterException() => tr.invalidParameterExceptionMessage,
  UsernameExistsException() => tr.usernameExistsExceptionMessage,
  CodeMismatchException() => tr.codeMismatchExceptionMessage,
  ExpiredCodeException() => tr.expiredCodeExceptionMessage,
  SignedOutException() => tr.signedOutExceptionMessage,
  NotAuthorizedServiceException() => tr.notAuthorizedServiceExceptionMessage,
  NetworkException() => tr.networkExceptionMessage,
  UserNotFoundException() => tr.userNotFoundExceptionMessage,
  UnknownAuthFailure(:final code) => switch (code) {
    'AUTH_RATE_LIMITED' => tr.authTryAgainLater,
    'ACCOUNT_DISABLED' => tr.authAccountDisabled,
    'AUTH_CODE_DELIVERY_UNAVAILABLE' => tr.authCodeDeliveryUnavailable,
    'OTP_LIMIT_REACHED' => tr.authOtpLimitReached,
    'NUMBER_OWN_ACCOUNT' => tr.authNumberOwnAccount,
    'NUMBER_IN_USE' => tr.authNumberInUse,
    'NUMBER_NOT_MOBILE' => tr.authNumberNotMobile,
    'NUMBER_INVALID' => tr.authNumberInvalid,
    'EMAIL_ALREADY_REGISTERED' => tr.signupContactRegistered,
    _ => null,
  },
};

String userErrorText(Object e, {String? message}) {
  // The account-limit refusal arrives in English from the server: say it in the person's language.
  if (e is UnknownDataFailure && e.code == 'LIMIT_EXCEEDED') return limitExceededText(message ?? e.message);
  // A server rule's own sentence travels inside the failure when the caller did not pass it separately.
  final declined = _paymentText(e);
  if (declined != null) return declined;
  final said = _withoutCode(message ?? switch (e) {
    UnknownDataFailure(:final message) => message,
    InvalidRequest(:final message) => message,
    // A sign-in step the server refused with its own sentence (a number already on another account, for one).
    UnknownAuthFailure(:final message) => message,
    _ => null,
  });
  if (said != null && said.isNotEmpty && isCustomerSafe(said)) return said;
  // A rule that failed with only its code: use its sentence when there is one.
  final bare = (said ?? '').trim();
  if (_bareCode.hasMatch(bare) && _codeText.containsKey(bare)) return _codeText[bare]!;
  if (e is UnknownDataFailure && _codeText.containsKey(e.code)) return _codeText[e.code]!;
  if (e is UnknownAuthFailure && _codeText.containsKey(e.code)) return _codeText[e.code]!;
  if (e is UnknownDataFailure && (e.code ?? '').startsWith('LOCKED_FIELD_')) return _codeText['LOCKED_FIELD']!;
  // A sign-in service refusal (too many codes, wrong code, expired code) has its own sentence on every screen,
  // including the full-page "couldn't load" view, which used to show "Something went wrong on our side".
  if (e is AuthFailure) {
    final auth = _authText(e);
    if (auth != null) return auth;
  }
  final raw = message ?? e.toString();
  final (group, text) = _classify(e, raw);
  final code = 'CLR-$group-${_suffix(raw)}';
  Sentry.captureMessage('$code $raw').ignore();
  return tr.errWithCode(text, code);
}

/// shared/limits.ts LimitExceededError: "…pay or be paid ₦LIMIT a day and has ₦LEFT left today. Next step." The amounts and
/// the next step are read from it; the words are the app's own.
String limitExceededText(String? serverText) {
  final t = serverText ?? '';
  final amounts = RegExp(r'₦([\d,]+(?:\.\d+)?)').allMatches(t).map((m) => '₦${m.group(1)}').toList();
  // Where ID is required before the first transaction there is no limit to quote (limits.ts ID_REQUIRED_TEXT).
  if (amounts.isEmpty && t.contains('first transaction')) return '${tr.verifyIdToStart}. ${tr.verifyIdToStartBody}';
  final next = t.contains('NIN') ? tr.verifyYourNinToContinue
      : t.contains('BVN') ? tr.limitAddBvnOrTomorrow
      : t.contains('tomorrow') ? tr.limitTryAgainTomorrow
      : t.contains('business') ? tr.verifyYourBusinessToContinue : tr.limitContactSupportToContinue;
  if (amounts.length < 2) return '${tr.accountLimitReached}. $next.';
  return tr.limitExceededAmounts(amounts[0], amounts[1], next);
}
