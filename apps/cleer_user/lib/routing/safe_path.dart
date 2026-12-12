/// Only a path inside this app may be used as a redirect target. Anything from a link or a
/// notification that looks like another site or scheme is ignored.
String? safeInternalPath(String? path) {
  if (path == null || path.isEmpty) return null;
  if (!path.startsWith('/') || path.startsWith('//') || path.contains('\\') || path.contains('://')) return null;
  return path;
}

/// The pages the welcome page's "Finish setting up" list opens: add a payout bank, choose how to get updates, and
/// add or verify an email. A new account may open them before pressing "Go to home".
bool isSetupStepPath(String path) =>
    const {'/profile/payout_destination', '/profile/manage_notifications', '/add_email', '/verify_email'}.contains(path);
