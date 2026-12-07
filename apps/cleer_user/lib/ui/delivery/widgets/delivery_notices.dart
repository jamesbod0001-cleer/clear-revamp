import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/utils/keys.dart';
import 'package:flutter/material.dart';

/// The deal was accepted, but the delivery part of it could not be saved (the buyer's courier price, or the seller's
/// corrected parcel weight). Said plainly, with what to do, wherever the person is in the app: never silently skipped.
/// Returns the text shown, so callers and tests can check it.
String showAcceptDeliveryProblem({Object? courierFailure, Object? parcelFailure}) {
  final text = [
    if (courierFailure != null) tr.dlvAcceptCourierNotAdded(_sentence(failureText(courierFailure))),
    if (parcelFailure != null) tr.dlvAcceptParcelNotSaved(_sentence(failureText(parcelFailure))),
  ].join('\n\n');
  if (text.isEmpty) return text;
  scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
    key: const ValueKey('acceptDeliveryProblem'),
    content: Text(text),
    duration: const Duration(seconds: 12),
    showCloseIcon: true,
  ));
  return text;
}

String _sentence(String t) {
  final s = t.trim();
  if (s.isEmpty) return s;
  return RegExp(r'[.!?]$').hasMatch(s) ? s : '$s.';
}
