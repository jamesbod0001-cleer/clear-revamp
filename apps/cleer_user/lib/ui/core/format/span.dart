import 'package:cleer/ui/core/localization/tr.dart';

/// A rule's length of time in words: "1 hour", "30 minutes". Whole hours read as hours.
String spanWords(Duration d) => d.inMinutes % 60 == 0 ? tr.gdHours(d.inHours) : tr.gdMinutes(d.inMinutes);

/// The name Cognito is given at sign-up until the ID check supplies the legal name (see create_account_view_model).
bool isPlaceholderName(String? firstName) => firstName == null || firstName.trim().isEmpty || firstName == 'Pending';
