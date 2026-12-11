import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// In a browser a PDF is shown by the browser's own viewer, in a new tab. (The in-app viewer draws pages with a
/// script fetched from another site, which this app's security rules rightly refuse, so it can never load here.)
const bool pdfOpensInBrowserTab = true;

/// A tab for one PDF. It is opened at once, inside the tap, so the browser does not block it as a pop-up; the PDF is
/// put in it when it has been built.
class PdfTab {
  PdfTab._(this._tab);
  final web.Window? _tab;

  /// Opens the empty tab, showing [waitText] until the PDF is ready. [opened] is false when the browser refused.
  static PdfTab open(String waitText) {
    final tab = web.window.open('', '_blank');
    try {
      tab?.document.title = waitText;
      tab?.document.body?.textContent = waitText;
    } catch (_) {
      // The wait text is a courtesy; the PDF still loads without it.
    }
    return PdfTab._(tab);
  }

  bool get opened => _tab != null;

  /// Puts the PDF in the tab.
  void show(Uint8List bytes) {
    final blob = web.Blob(<web.BlobPart>[bytes.toJS].toJS, web.BlobPropertyBag(type: 'application/pdf'));
    _tab!.location.href = web.URL.createObjectURL(blob);
  }

  /// Closes the tab when the PDF could not be built, so no blank tab is left behind.
  void close() {
    try {
      _tab?.close();
    } catch (_) {}
  }
}
