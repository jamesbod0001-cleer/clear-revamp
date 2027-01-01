import 'package:web/web.dart' as web;

/// Reloads the page at the same address, which fetches the newest version of the app.
void reloadPage() => web.window.location.reload();
